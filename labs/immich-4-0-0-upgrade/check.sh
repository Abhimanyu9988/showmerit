#!/usr/bin/env bash
# Immich 3.4.3 to 4.0.0, with Immich's own docker-compose.yml files: what starts, what stops, and is the picture still there?
# Docker on Linux, no cloud, $0. One user and one picture; the machine learning container isn't started.
set -uo pipefail
cd "$(dirname "$0")"; OUT=${OUT:-evidence/local}; mkdir -p "$OUT"; OUT=$(realpath "$OUT"); W=$(mktemp -d); T="$OUT/results.tsv"
API=http://localhost:2283/api; REL=https://github.com/immich-app/immich/releases/download
PG=ghcr.io/immich-app/postgres
OLDPG=$PG:14-vectorchord0.4.3-pgvectors0.2.0@sha256:bcf63357191b76a916ae5eb93464d65c07511da41e3bf7a8416db519b40b1c23 # 3.4.3's own file
TAG=$PG:19-vectorchord1.5.0-upgrade                                                                                    # the tag, as it is today
PIN=$TAG@sha256:0ea64a51f0357fe92ddcc1883c5a84787de27624000d0557c781bff3fad46e1e                                       # the digest users report from release day
NEWPG=$PG:19-vectorchord1.5.0
printf 'case\tstep\tresult\tdetail\n' > "$T"
row() { printf '%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$(tr '\t\n' '  ' <<<"${4:-}" | sed 's/  */ /g;s/ $//' | cut -c1-420)" | tee -a "$T"; }
date -u +%FT%TZ | tee "$OUT/about.txt"; { docker --version; docker compose version; uname -r; } | tee -a "$OUT/about.txt"
curl -fsS -H "Authorization: Bearer ${GH_TOKEN:-}" 'https://api.github.com/repos/immich-app/immich/releases?per_page=4' | jq -r '.[]|"release \(.tag_name) \(.published_at) prerelease=\(.prerelease)"' | tee -a "$OUT/about.txt"
tok=$(curl -fsS 'https://ghcr.io/token?scope=repository:immich-app/immich-server:pull' | jq -r .token)
curl -fsS -H "Authorization: Bearer $tok" 'https://ghcr.io/v2/immich-app/immich-server/manifests/v4.0.1' -o /dev/null -w 'immich-server:v4.0.1 on ghcr.io: HTTP %{http_code}\n' 2>/dev/null | tee -a "$OUT/about.txt"
for v in v3.4.3 v4.0.0; do for f in docker-compose.yml example.env; do curl -fsSL "$REL/$v/$f" -o "$OUT/$v-$f"; done; done
for i in $OLDPG $TAG $PIN $NEWPG ghcr.io/immich-app/immich-server:v3.4.3 ghcr.io/immich-app/immich-server:v4; do
  docker pull -q "$i" >/dev/null 2>"$W/e" || cat "$W/e"
  echo "image $i | built $(docker image inspect -f '{{.Created}} | {{index .RepoDigests 0}} | revision {{index .Config.Labels "org.opencontainers.image.revision"}}' "$i")" | tee -a "$OUT/about.txt"
done
for i in "$TAG" "$PIN"; do docker run --rm --entrypoint sh "$i" -c 'cat $(find / -name major-upgrade.sh -not -path "/proc/*" 2>/dev/null | head -1)' > "$OUT/major-upgrade-$([ "$i" = "$TAG" ] && echo tag || echo pinned).sh"; done
python3 - "$W/pic.png" <<'P'
import sys,zlib,struct
w=h=640; raw=b''.join(b'\0'+bytes(c for x in range(w) for c in (x*255//w,y*255//h,(x*y)%256)) for y in range(h))
c=lambda t,d: struct.pack('>I',len(d))+t+d+struct.pack('>I',zlib.crc32(t+d))
open(sys.argv[1],'wb').write(b'\x89PNG\r\n\x1a\n'+c(b'IHDR',struct.pack('>IIBBBBB',w,h,8,2,0,0,0))+c(b'IDAT',zlib.compress(raw))+c(b'IEND',b''))
P
SUM=$(sha256sum < "$W/pic.png" | cut -d' ' -f1)
dbimg() { sed -i -E "s#^( *image: )ghcr.io/immich-app/postgres:.*#\1$1#" docker-compose.yml; }
ver() { sed -i "s/^IMMICH_VERSION=.*/IMMICH_VERSION=$1/" .env; }
# MOUNT18=1: the data folder is mounted one level higher, as PostgreSQL 18 images want it
files() { cp "$OUT/$1-docker-compose.yml" docker-compose.yml; [ -z "${MOUNT18:-}" ] || sed -i 's#:/var/lib/postgresql/data$#:/var/lib/postgresql#' docker-compose.yml; }
up() { docker compose up -d "$@" >>"$W/up.log" 2>&1; }
down() { docker compose down >/dev/null 2>&1; }
sql() { docker exec -i immich_postgres psql -X -At -v ON_ERROR_STOP=1 -U "${DBU:-postgres}" -d "${2:-immich}" -c "$1" 2>&1; }
waitdb() { for _ in $(seq 60); do docker exec immich_postgres pg_isready -q -h 127.0.0.1 2>/dev/null && return 0; [ "$(docker inspect -f '{{.RestartCount}}' immich_postgres 2>/dev/null || echo 0)" -ge 2 ] && return 1; sleep 2; done; return 1; }
# is Immich up, can the user log in, is the picture the same to the byte?
look() { # case, step
  local ok=no v= got= tk= ; for _ in $(seq 75); do curl -fs -m 3 $API/server/ping >/dev/null 2>&1 && { ok=yes; break; }
    [ "$(docker inspect -f '{{.RestartCount}}' immich_server 2>/dev/null || echo 0)" -ge 3 ] && break
    [ "$(docker inspect -f '{{.RestartCount}}' immich_postgres 2>/dev/null || echo 0)" -ge 4 ] && break; sleep 2; done
  # the plugin is loaded some seconds after the web server answers: wait until it is either updated or refused
  if [ $ok = yes ]; then for _ in $(seq 45); do grep -q plugin_name_uq <(docker logs immich_server 2>&1) && break; grep -q 'v4' .env && [ "$(sql "select version from plugin where name='immich-plugin-core'")" != 2.0.1 ] && break; grep -q 'v3.4.3' .env && break; sleep 2; done; fi
  sleep 4; docker logs immich_server > "$OUT/$1-$(tr ' ,' '--' <<<"$2")-server.log" 2>&1; docker logs immich_postgres > "$OUT/$1-$(tr ' ,' '--' <<<"$2")-database.log" 2>&1
  curl -fs -m 3 $API/server/ping >/dev/null 2>&1 || ok=no
  if [ $ok = yes ]; then
    v=$(curl -fs $API/server/version | jq -r '"\(.major).\(.minor).\(.patch)"'); tk=$(curl -fs $API/auth/login -H 'content-type: application/json' -d '{"email":"a@example.com","password":"lab-password-1"}' | jq -r .accessToken)
    got=$(curl -fs -H "Authorization: Bearer $tk" "$API/assets/$(cat asset)/original" | sha256sum | cut -d' ' -f1)
    row "$1" "$2" starts "Immich $v, PostgreSQL $(sql 'show server_version' | cut -d. -f1 | cut -d' ' -f1), picture $([ "$got" = "$SUM" ] && echo same || echo MISSING)"
  else row "$1" "$2" "DOES NOT START" "$(err)"; fi
  [ $ok = no ] || row "$1" "$2: plugin" "$(sql "select name, version from plugin order by 1,2" | xargs)" "$(docker logs immich_server 2>&1 | sed -E 's/\x1b\[[0-9;]*m//g; s/.*(AM|PM) +//' | grep -m1 plugin_name_uq)"
}
err() { { docker logs immich_server 2>&1; docker logs immich_postgres 2>&1; } | sed -E 's/\x1b\[[0-9;]*m//g' | grep -aE 'FATAL|PostgresError|PANIC|fatal|is not the install user|could not (access|load)|incompatible|holds no|out of range|Migrations failed' | sed -E 's/[0-9-]{10} [0-9:.]+ (UTC|GMT) \[[0-9]+\] //g; s/\[Nest\] [0-9]+ +- [0-9/, :]+[AP]M//' | sort | uniq -c | sort -rn | sed -E 's/^ *[0-9]+ //' | head -3; }
upgrade() { # case, label, image: the database step of the guide
  dbimg "$3"; up database; local ok=no
  for _ in $(seq 90); do grep -q 'Major upgrade .* complete' <(docker logs immich_postgres 2>&1) && { ok=yes; break; }; [ "$(docker inspect -f '{{.RestartCount}}' immich_postgres 2>/dev/null || echo 0)" -ge 2 ] && break; sleep 2; done
  docker logs immich_postgres > "$OUT/$1-$2-upgrade.log" 2>&1
  if [ $ok = yes ]; then waitdb; row "$1" "database 14 to 19, $2" done "$(docker logs immich_postgres 2>&1 | grep -aoE 'retrying with --copy' | head -1)"
  else row "$1" "database 14 to 19, $2" FAILS "$(docker logs immich_postgres 2>&1 | sed -E 's/\x1b\[[0-9;]*m//g' | grep -aE 'fatal|FATAL|ERROR|not the install user|could not' | sed -E 's/[0-9]{8}T[0-9.]+/TIME/g; s/[0-9-]{10} [0-9:.]+ (UTC|GMT) \[[0-9]+\] //g' | awk '!s[$0]++' | head -4)"; fi
  down; [ $ok = yes ]; }
new() { files v4.0.0; ver v4; up immich-server; }              # 4.0.0's own compose file, as it can be downloaded today
old() { files v3.4.3; ver v3.4.3; up immich-server; }          # back to 3.4.3's own file and image
take() { down; cd "$W"; sudo rm -rf c; sudo cp -a "$1" c; cd c; DBU=$(sed -n 's/^DB_USERNAME=//p' .env); echo "::group::$1 $2"; }
fin() { down; echo "::endgroup::"; }
base() { # folder, database user: a normal 3.4.3 with one user and one picture
  mkdir -p "$W/$1"; cd "$W/$1"; cp "$OUT/v3.4.3-example.env" .env; ver v3.4.3; sed -i "s/^DB_USERNAME=.*/DB_USERNAME=$2/" .env; DBU=$2; files v3.4.3; [ -z "${OLDIMG:-}" ] || dbimg "$OLDIMG"; up immich-server
  for _ in $(seq 90); do curl -fs $API/server/ping >/dev/null 2>&1 && break; sleep 2; done
  curl -s $API/auth/admin-sign-up -H 'content-type: application/json' -d '{"email":"a@example.com","password":"lab-password-1","name":"Lab"}' > "$OUT/$1-signup.json"
  tk=$(curl -s $API/auth/login -H 'content-type: application/json' -d '{"email":"a@example.com","password":"lab-password-1"}' | jq -r .accessToken)
  curl -s -H "Authorization: Bearer $tk" $API/assets -F "assetData=@$W/pic.png" -F deviceAssetId=lab-1 -F deviceId=lab -F fileCreatedAt=2026-12-01T10:00:00.000Z -F fileModifiedAt=2026-12-01T10:00:00.000Z > "$OUT/$1-upload.json"
  jq -r .id "$OUT/$1-upload.json" > asset; sleep 10; look "$1" "3.4.3 before"; sql '\dx' > "$OUT/$1-extensions.txt"; down; }

base base postgres
base userimmich immich
PG18=$PG:18-vectorchord0.5.3-pgvector0.8.1; docker pull -q $PG18 >/dev/null; MOUNT18=1 OLDIMG=$PG18 base base18 postgres

take base "guide"; upgrade guide tag "$TAG" && { new; look guide "then 4.0.0"
  # the way back that the upgrade image prints at the end
  down; sudo rm -rf postgres/19; sudo sh -c 'cd postgres && mv 14.bak/* . && rmdir 14.bak'; old; look guide "way back as the log says"; }; fin
take base "guide pinned"; upgrade guide pinned "$PIN" && { new; look guide "pinned, then 4.0.0"; }; fin

take base "only new compose file"; new; look skip "4.0.0 file, upgrade step skipped"; down; old; look skip "back to the 3.4.3 file"; fin

take base "server only"; files v4.0.0; dbimg "$OLDPG"; ver v4; up immich-server; look keep14 "4.0.0 on the old PostgreSQL 14"; down; old; look keep14 "3.4.3 again on that database"; fin
take base "server only, database later"; files v4.0.0; dbimg "$OLDPG"; ver v4; up immich-server; look later "4.0.0 on the old PostgreSQL 14"; down; upgrade later tag "$TAG" && { new; look later "then PostgreSQL 19"; }; fin

for db in immich postgres; do for k in tag pinned; do
  take base "vectors in $db, $k"; up database; waitdb; sleep 3; sql 'CREATE EXTENSION vectors' $db > "$OUT/vectors-$db-$k-create.txt"; row "vectors-$db" "leftover put in the $db database" "$(sql "select extversion from pg_extension where extname='vectors'" $db)" "$(tail -1 "$OUT/vectors-$db-$k-create.txt")"; down
  if upgrade "vectors-$db" $k "$([ $k = tag ] && echo "$TAG" || echo "$PIN")"; then new; look "vectors-$db" "$k, then 4.0.0"
  else old; look "vectors-$db" "$k failed, back to the 3.4.3 file"; row "vectors-$db" "fix on the old image: DROP EXTENSION vectors" "$(sql 'DROP EXTENSION vectors' $db | tail -1)"; down; upgrade "vectors-$db" "$k-after-drop" "$PIN" && { new; look "vectors-$db" "$k after drop, then 4.0.0"; }; fi; fin
done; done

take userimmich "installed as immich"; upgrade userimmich tag "$TAG" && { new; look userimmich "then 4.0.0"; }; fin
take base "user changed later"; up database; waitdb; sleep 3; sql "CREATE ROLE immich SUPERUSER LOGIN PASSWORD 'postgres'" > "$OUT/userlater-role.txt"; down; sed -i 's/^DB_USERNAME=.*/DB_USERNAME=immich/' .env; DBU=immich
old; look userlater "3.4.3 with DB_USERNAME=immich"; down
upgrade userlater tag "$TAG" || { sed -i 's/POSTGRES_USER: .*/POSTGRES_USER: postgres/' docker-compose.yml; upgrade userlater "POSTGRES_USER-postgres-for-this-step" "$TAG" && { new; look userlater "then 4.0.0 with DB_USERNAME=immich"; }; }; fin

take base "face value too big"; up database; waitdb; sleep 3
sql '\d asset_face' > "$OUT/face-tables.txt"; sql '\d face_search' >> "$OUT/face-tables.txt"; sql '\d smart_search' >> "$OUT/face-tables.txt"
sql "with f as (insert into asset_face (\"assetId\") select id from asset limit 1 returning id) insert into face_search (\"faceId\", embedding) select id, ('[' || '-1580917000000' || repeat(',0.1',511) || ']')::vector from f" > "$OUT/face-insert.txt"
Q='select count(*) from face_search where exists (select 1 from unnest(embedding::real[]) x where abs(x) > 65504)'
row face "rows with a value too big, found on 3.4.3" "$(sql "$Q")" "$(tail -1 "$OUT/face-insert.txt")"; down
files v4.0.0; dbimg "$OLDPG"; ver v4; up immich-server; look face "4.0.0"
row face "delete that one row" "$(sql 'delete from face_search where exists (select 1 from unnest(embedding::real[]) x where abs(x) > 65504)' | tail -1)"; docker compose restart immich-server >/dev/null 2>&1; down; up immich-server; look face "4.0.0 after the delete"; fin
export MOUNT18=1
for k in tag pinned; do take base18 "from PostgreSQL 18, $k"; files v3.4.3; i=$([ $k = tag ] && echo "$TAG" || echo "$PIN"); dbimg "$i"; up database
  for _ in $(seq 30); do grep -qE 'Major upgrade .* complete|init process complete' <(docker logs immich_postgres 2>&1) && break; sleep 2; done; waitdb; docker logs immich_postgres > "$OUT/from18-$k-upgrade.log" 2>&1
  row from18 "the same step from PostgreSQL 18, $k" "$(grep -q 'Major upgrade 18 -> 19 complete' "$OUT/from18-$k-upgrade.log" && echo done || echo 'NOT UPGRADED')" "pictures in the database it started: $(sql 'select count(*) from asset' | head -1); old folder: $(sudo sh -c 'cat postgres/18/docker/PG_VERSION postgres/18/docker.bak/PG_VERSION 2>/dev/null' | xargs) still there"; down
  new; look from18 "$k, then 4.0.0"
  if [ $k = pinned ]; then # Immich looks empty. Is today's image enough, or does the new empty folder have to go first?
    down; files v3.4.3; dbimg "$TAG"; up database; waitdb; docker logs immich_postgres > "$OUT/from18-again-upgrade.log" 2>&1; row from18 "today's image on top of that" "$(grep -q 'Major upgrade 18 -> 19 complete' "$OUT/from18-again-upgrade.log" && echo done || echo 'STILL EMPTY')" "pictures: $(sql 'select count(*) from asset' | head -1)"; down
    sudo mv postgres/data empty-19; files v3.4.3; upgrade from18 "tag-after-moving-the-empty-folder-away" "$TAG" && { new; look from18 "empty folder moved away, then 4.0.0"; }
  fi; fin; done; unset MOUNT18

# somebody who pulled the tag on release day still has that image: "up" doesn't ask for a newer one
docker tag "$PIN" "$TAG"; take base "tag pulled on release day"; up database; waitdb; sleep 3; sql 'CREATE EXTENSION vectors' >/dev/null; down
upgrade staletag "release-day-copy" "$TAG"; dbimg "$TAG"; docker compose pull -q database 2>/dev/null; upgrade staletag "after-docker-compose-pull" "$TAG" && { new; look staletag "then 4.0.0"; }; fin
echo; column -t -s$'\t' "$T" | cut -c1-260
