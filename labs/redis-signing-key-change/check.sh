#!/usr/bin/env bash
# Redis changed the key that signs packages.redis.io on 16 December 2026. What breaks with the old key, and does Redis's own fix work?
# Keys and package manager settings only. Docker on Linux, no cloud, $0. Scratch files stay in a new folder under /tmp.
set -uo pipefail
cd "$(dirname "$0")"; OUT=${OUT:-evidence/local}; mkdir -p "$OUT"; OUT=$(realpath "$OUT"); W=$(mktemp -d); T="$OUT/results.tsv"
OLD=54318FA4052D1E61A6B6F7BB5F4349D6BF53AA0C
printf 'system\tcase\texit\twhat it said\n' > "$T"
row() { printf '%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$(tr '\t\n' '  ' <<<"$4" | sed 's/  */ /g' | cut -c1-420)" | tee -a "$T"; }
date -u +%FT%TZ | tee "$OUT/date.txt"; docker --version | tee -a "$OUT/date.txt"

# --- the three key addresses
for u in gpg keys/deb keys/rpm; do
  code=$(curl -sS -o "$W/k" -w '%{http_code}' "https://packages.redis.io/$u")
  fpr=$(gpg --show-keys --with-colons "$W/k" 2>/dev/null | awk -F: '/^fpr/{print $10}' | xargs)
  row "https://packages.redis.io/$u" "what the address gives" "HTTP $code" "${fpr:-no key}"
done
# --- the old key, as it sits on servers and in images that were set up before 16 December. Its own address no longer gives it.
found=no
for s in keyserver.ubuntu.com keys.openpgp.org; do
  curl -fsS "https://$s/pks/lookup?op=get&options=mr&search=0x$OLD" -o "$W/old.asc" && gpg --show-keys --with-colons "$W/old.asc" 2>/dev/null | grep -q "^fpr:*$OLD" && { echo "old key from $s" | tee -a "$OUT/date.txt"; found=yes; break; }
done
[ $found = yes ] || { echo "the old key can't be found"; exit 1; }
gpg --show-keys "$W/old.asc" > "$OUT/old-key.txt" 2>&1; gpg --dearmor < "$W/old.asc" > "$W/old.gpg"; chmod 755 "$W"; chmod 644 "$W"/old.*

last() { grep -aE 'NO_PUBKEY|Missing key|not signed|no valid OpenPGP|403|GPG check FAILED|NOKEY|not correct for this package|Failed to|Curl error|Error:|^E:' "$1" | tail -3; }

# --- Debian and Ubuntu
cat > "$W/new-deb.sh" <<'X'
set -e
curl -fsSL https://packages.redis.io/keys/deb | gpg --dearmor --yes -o /usr/share/keyrings/redis-archive-keyring.gpg
chmod 644 /usr/share/keyrings/redis-archive-keyring.gpg
echo "deb [signed-by=/usr/share/keyrings/redis-archive-keyring.gpg] https://packages.redis.io/deb $(. /etc/os-release; echo $VERSION_CODENAME) main" > /etc/apt/sources.list.d/redis.list
apt-get update
X
cat > "$W/find-old.sh" <<'X'
for f in /usr/share/keyrings/* /etc/apt/keyrings/* /etc/apt/trusted.gpg /etc/apt/trusted.gpg.d/*; do
  gpg --show-keys "$f" 2>/dev/null | grep -q 54318FA4052D1E61A6B6F7BB5F4349D6BF53AA0C && echo "$f"
done
true
X
SRC='echo "deb [signed-by=/usr/share/keyrings/redis-archive-keyring.gpg] https://packages.redis.io/deb $(. /etc/os-release; echo $VERSION_CODENAME) main" > /etc/apt/sources.list.d/redis.list'
for d in debian:12 debian:13 ubuntu:22.04 ubuntu:24.04 ubuntu:26.04; do
  n=${d/:/-}; c="redis-key-$n"
  docker run -d --name "$c" -v "$W:/w:ro" "$d" sleep 3600 >/dev/null || { row "$d" "start" 1 "no such image"; continue; }
  into() { docker exec -e DEBIAN_FRONTEND=noninteractive "$c" bash -c "$1" > "$2" 2>&1; }
  x() { into "$1" "$OUT/$n-$2.txt"; }
  into 'apt-get update && apt-get install -y curl gpg ca-certificates' "$W/prepare-$n.txt" || { row "$d" "prepare" 1 "$(tail -2 "$W/prepare-$n.txt")"; continue; }
  # 1. a new build that still follows the old instructions
  x 'curl -fsSL https://packages.redis.io/gpg | gpg --dearmor -o /tmp/k.gpg && echo key saved' old-address; row "$d" "old instructions, nothing cached: fetch the key" $? "$(tail -2 "$OUT/$n-old-address.txt")"
  # 2. the old key is already there: a server, a cached layer or a base image from before 16 December
  x "cp /w/old.gpg /usr/share/keyrings/redis-archive-keyring.gpg; $SRC; apt-get update" old-key; row "$d" "old key already there: apt-get update" $? "$(last "$OUT/$n-old-key.txt")"
  x 'apt-get install -y jq' other-package; row "$d" "old key already there: install another package after that" $? "$(tail -1 "$OUT/$n-other-package.txt")"
  # 3. Redis's search for the old key, then Redis's new instructions
  x 'bash /w/find-old.sh' find-old; row "$d" "Redis's loop that finds the old key" $? "$(cat "$OUT/$n-find-old.txt")"
  x 'bash /w/new-deb.sh' new-key; row "$d" "new instructions: apt-get update" $? "$(last "$OUT/$n-new-key.txt")"
  x 'apt-get install -y redis-server && apt-cache policy redis-server | sed -n 2p && redis-server --version' new-key-redis; row "$d" "new instructions: install redis-server" $? "$(grep -a 'Installed:\|^Redis server v' "$OUT/$n-new-key-redis.txt" | cut -c1-60)"
  x 'bash /w/find-old.sh' find-old-after; row "$d" "old key left after that" $? "$(cat "$OUT/$n-find-old-after.txt")"
  # 4. the old key in a second place apt trusts, which the new instructions don't touch
  x 'cp /w/old.gpg /etc/apt/trusted.gpg.d/redis.gpg; apt-get update && echo update ok; bash /w/find-old.sh' old-key-second-place; row "$d" "new key works, old key also in trusted.gpg.d: apt-get update, then the loop" $? "$(tail -2 "$OUT/$n-old-key-second-place.txt")"
  docker stop -t 1 "$c" >/dev/null
done

# --- the same in a Dockerfile: does the build stop, and does a cached key change the message?
for d in debian:13 ubuntu:24.04; do
  n=${d/:/-}; mkdir -p "$W/b-$n"; cp "$W/old.gpg" "$W/b-$n/"
  printf 'FROM %s\nRUN apt-get update && apt-get install -y curl gpg ca-certificates\nCOPY old.gpg /usr/share/keyrings/redis-archive-keyring.gpg\nRUN %s && apt-get update && apt-get install -y redis-server\n' "$d" "$SRC" > "$W/b-$n/Dockerfile"
  docker build --progress=plain "$W/b-$n" > "$OUT/build-$n-old-key.txt" 2>&1; row "$d" "docker build with the old key in an earlier layer" $? "$(last "$OUT/build-$n-old-key.txt")"
  printf 'FROM %s\nRUN apt-get update && apt-get install -y curl gpg ca-certificates\nRUN curl -fsSL https://packages.redis.io/gpg | gpg --dearmor -o /usr/share/keyrings/redis-archive-keyring.gpg\n' "$d" > "$W/b-$n/Dockerfile"
  docker build --progress=plain "$W/b-$n" > "$OUT/build-$n-old-address.txt" 2>&1; row "$d" "docker build that fetches the key from the old address" $? "$(grep -a 'curl:\|gpg:\|did not complete' "$OUT/build-$n-old-address.txt" | tail -3)"
done

# --- Rocky Linux
for v in 8 9 10; do
  d=rockylinux/rockylinux:$v; n=rocky-$v; c="redis-key-$n"
  docker run -d --name "$c" -v "$W:/w:ro" "$d" sleep 3600 >/dev/null || { row "$d" "start" 1 "no such image"; continue; }
  into() { docker exec "$c" bash -c "$1" > "$2" 2>&1; }
  repo() { echo "printf '[Redis]\nname=Redis\nbaseurl=https://packages.redis.io/rpm/rockylinux$v\nenabled=1\ngpgcheck=1\ngpgkey=$1\n' > /etc/yum.repos.d/redis.repo; dnf clean all -q; "; }
  into 'dnf install -y gnupg2' "$W/prepare-$n.txt"
  x "$(repo https://packages.redis.io/gpg) dnf install -y redis" old-address; row "$d" "repo file with the old key address, nothing imported: dnf install redis" $? "$(last "$OUT/$n-old-address.txt")"
  x "cp /w/old.asc /etc/pki/rpm-gpg/redis-old.asc; rpm --import /w/old.asc; rpm -q gpg-pubkey | grep -i bf53aa0c; $(repo file:///etc/pki/rpm-gpg/redis-old.asc) dnf install -y redis" old-key; row "$d" "old key already imported: dnf install redis" $? "$(last "$OUT/$n-old-key.txt")"
  x 'dnf makecache; dnf install -y jq' other-package; row "$d" "old key already imported: install another package" $? "$(tail -1 "$OUT/$n-other-package.txt")"
  x 'rpm -e gpg-pubkey-bf53aa0c; e=$?; echo "old keys left: $(rpm -q gpg-pubkey | grep -ci bf53aa0c)"; exit $e' remove-old; row "$d" "Redis's command that takes the old key out" $? "$(tail -2 "$OUT/$n-remove-old.txt")"
  x "curl -fsSL https://packages.redis.io/keys/rpm -o /tmp/redis-rpm.asc && gpg --show-keys /tmp/redis-rpm.asc && rpm --import /tmp/redis-rpm.asc && $(repo https://packages.redis.io/keys/rpm) dnf install -y redis && redis-server --version" new-key; row "$d" "new instructions: dnf install redis" $? "$(tail -1 "$OUT/$n-new-key.txt" | cut -c1-60)"
  docker stop -t 1 "$c" >/dev/null
done

# --- Rocky and Alma 8 again, each case in a fresh container: their own repository has an older redis as a module
for d in rockylinux/rockylinux:8 almalinux:8; do
  for how in as-written module-off module-off-old-key; do
    n=el8-${d%%[:/]*}-$how; c="redis-key-$n"
    docker run -d --name "$c" -v "$W:/w:ro" "$d" sleep 3600 >/dev/null || { row "$d" "start" 1 "no such image"; continue; }
    into() { docker exec "$c" bash -c "$1" > "$2" 2>&1; }
    into 'dnf install -y gnupg2' "$W/prepare-$n.txt"
    key="curl -fsSL https://packages.redis.io/keys/rpm -o /tmp/redis-rpm.asc && gpg --show-keys /tmp/redis-rpm.asc && rpm --import /tmp/redis-rpm.asc"; url=https://packages.redis.io/keys/rpm; off=true
    [ $how = as-written ] || off='dnf module disable -y redis'
    [ $how != module-off-old-key ] || { key='cp /w/old.asc /etc/pki/rpm-gpg/redis-old.asc && rpm --import /w/old.asc'; url=file:///etc/pki/rpm-gpg/redis-old.asc; }
    v=8; x "$key && $(repo $url) $off && dnf install -y redis && redis-server --version && dnf -q repoquery --installed --qf '%{name}-%{version} from %{from_repo}' redis" install
      e=$?; row "$d" "fresh container, $how: dnf install redis" $e "$([ $e = 0 ] && tail -2 "$OUT/$n-install.txt" | cut -c1-60 || last "$OUT/$n-install.txt")"
    [ $how != as-written ] || { x 'dnf list --showduplicates redis; dnf module list redis' versions; }
    docker stop -t 1 "$c" >/dev/null
  done
done

# --- images: do they carry Redis's package address, and does apt-get update still work in them?
for i in redis:latest redis:8 redis:7 redis:alpine valkey/valkey:latest redis/redis-stack:latest redis/redis-stack-server:latest cloudron/base:6.0.2 cloudron/base:6.0.1; do
  docker pull -q "$i" >/dev/null 2>"$W/e" || { row "$i" "image" - "can't be pulled: $(tail -1 "$W/e" | cut -c1-120)"; continue; }
  built=$(docker image inspect -f '{{.Created}} {{index .RepoDigests 0}}' "$i"); f="$OUT/image-$(tr '/:' '--' <<<"$i").txt"
  src=$(docker run --rm -u 0 --entrypoint sh "$i" -c 'grep -rhs packages.redis.io /etc/apt/sources.list /etc/apt/sources.list.d /etc/yum.repos.d /etc/apk/repositories | head -2')
  row "$i" "Redis's package address in it" "$([ -n "$src" ] && echo yes || echo no)" "$built ${src:+| $src}"
  [ -z "$src" ] || { docker run --rm -u 0 --entrypoint sh "$i" -c 'apt-get update' > "$f" 2>&1; row "$i" "apt-get update in it" $? "$(last "$f")"; }
done
echo; cat "$T"
