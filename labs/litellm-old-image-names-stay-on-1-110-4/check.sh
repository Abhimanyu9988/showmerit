#!/usr/bin/env bash
# LiteLLM stopped publishing the images litellm-database and litellm-non_root (and the chart litellm-helm) in v1.111.0.
# What do the old names give you today, and does the normal image take over with the same database and the same keys?
# Versions and settings only. Nothing here tries any of the bugs. The keys below are made up for this run.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
OUT=${OUT:-evidence/local}; case $OUT in /*) ;; *) OUT=$HERE/$OUT;; esac
mkdir -p "$OUT"
date -u +"start %F %T UTC" > "$OUT/when.txt"

# 1. every release tag the registry has, newest version per name
python3 - "$OUT/tags.tsv" <<'P'
import json, re, sys, urllib.request
def get(u, h={}):
    r = urllib.request.urlopen(urllib.request.Request(u, headers=h), timeout=60)
    return json.load(r), r.headers
def key(t):
    m = re.match(r"^v?(\d+)\.(\d+)\.(\d+)$", t)
    return tuple(map(int, m.groups())) if m else None
with open(sys.argv[1], "w") as f:
    f.write("name on ghcr.io\tnewest x.y.z tag\tnewest 1.108.x tag\thas 1.114.1 or 1.114.2\n")
    for repo in ("berriai/litellm", "berriai/litellm-database", "berriai/litellm-non_root", "berriai/litellm-helm", "berriai/litellm/chart/litellm"):
        try:
            tok = get(f"https://ghcr.io/token?scope=repository:{repo}:pull")[0]["token"]
            tags, last = [], ""
            while True:
                page = get(f"https://ghcr.io/v2/{repo}/tags/list?n=1000" + (f"&last={last}" if last else ""), {"Authorization": "Bearer " + tok})[0].get("tags") or []
                if not page: break
                tags += page; last = page[-1]
                if len(page) < 1000: break
            v = sorted({key(t) for t in tags if key(t)})
            lts = [x for x in v if x[:2] == (1, 108)]
            s = lambda x: ".".join(map(str, x)) if x else "none"
            f.write(f"{repo}\t{s(v[-1] if v else None)}\t{s(lts[-1] if lts else None)}\t{'yes' if {(1,114,1),(1,114,2)} & set(v) else 'no'}\n")
        except Exception as e:
            f.write(f"{repo}\terror {type(e).__name__} {e}\t-\t-\n")
P

# 2. what the old names give on the other two registries too
: > "$OUT/old-names.tsv"
for ref in docker.litellm.ai/berriai/litellm-database docker.litellm.ai/berriai/litellm-non_root docker.io/litellm/litellm-database docker.io/litellm/litellm-non_root; do
  for t in latest main-stable; do
    if docker pull -q "$ref:$t" >/dev/null 2>&1; then
      v=$(docker run --rm --network none --entrypoint sh "$ref:$t" -c 'for p in /app/.venv/bin/python python3 python; do $p -c "import importlib.metadata as m; print(m.version(\"litellm\"))" 2>/dev/null && exit 0; done' | tail -1)
      printf '%s\t%s\t%s\n' "$ref:$t" "${v:-unreadable}" "$(docker image inspect "$ref:$t" --format '{{.Created}}' | cut -c1-10)" >> "$OUT/old-names.tsv"
      [ "$t" = main-stable ] && docker image prune -af >/dev/null 2>&1
    else printf '%s\tnot there\t-\n' "$ref:$t" >> "$OUT/old-names.tsv"; fi
  done
done

# 3. the charts: old name and new name
{ for c in oci://ghcr.io/berriai/litellm-helm oci://ghcr.io/berriai/litellm/chart/litellm; do
    echo "## $c"; helm show chart "$c" 2>&1 | grep -E '^(name|version|appVersion|deprecated):|rror'
    helm template t "$c" 2>&1 | grep -E 'image:.*litellm|^Error' | sed 's/^ *//' | sort -u | cut -c1-300
  done; } > "$OUT/charts.txt"

# 4. swap test: old image with a database, make a key, then the normal image on the same database
cat > /tmp/config.yaml <<'C'
model_list:
  - model_name: fake
    litellm_params: {model: openai/fake, api_key: not-a-key, api_base: "http://127.0.0.1:9"}
C
chmod 644 /tmp/config.yaml
R=$OUT/swap.tsv; printf 'step\tresult\n' > "$R"; row() { printf '%s\t%s\n' "$1" "$2" | tee -a "$R"; }
MK=sk-lab-$(head -c 12 /dev/urandom | od -An -tx1 | tr -d ' \n'); SALT=sk-salt-lab
start() { # image
  docker rm -f proxy >/dev/null 2>&1
  docker run -d --name proxy --network lab -p 4000:4000 -v /tmp/config.yaml:/app/config.yaml:ro \
    -e DATABASE_URL=postgresql://llm:llm@db:5432/llm -e LITELLM_MASTER_KEY="$MK" -e LITELLM_SALT_KEY="$SALT" "$1" --config /app/config.yaml --port 4000 >/dev/null
  for i in $(seq 1 100); do curl -fsS -m 3 localhost:4000/health/readiness >/tmp/ready.json 2>/dev/null && return 0; [ "$(docker inspect -f '{{.State.Running}}' proxy)" = true ] || return 1; sleep 3; done; return 1; }
ver() { docker exec proxy sh -c 'for p in /app/.venv/bin/python python3 python; do $p -c "import importlib.metadata as m; print(m.version(\"litellm\"))" 2>/dev/null && exit 0; done' | tail -1; }
db() { python3 -c 'import json;print(json.load(open("/tmp/ready.json")).get("db"))' 2>/dev/null; }
code() { curl -s -m 20 -o /tmp/body.json -w '%{http_code}' "$@"; }
docker network create lab >/dev/null
for old in ghcr.io/berriai/litellm-database:main-stable ghcr.io/berriai/litellm-non_root:main-stable; do
  n=${old##*/}
  docker rm -f db proxy >/dev/null 2>&1
  docker run -d --name db --network lab -e POSTGRES_USER=llm -e POSTGRES_PASSWORD=llm postgres:17-alpine >/dev/null; sleep 8
  docker pull -q "$old" >/dev/null 2>&1
  if start "$old"; then row "$n starts" "yes, litellm $(ver), db $(db), user $(docker exec proxy id -u)"; else row "$n starts" "no"; docker logs --tail 40 proxy > "$OUT/$n-failed.log" 2>&1; fi
  c=$(code -H "Authorization: Bearer $MK" -H 'Content-Type: application/json' -d '{"key_alias":"lab"}' localhost:4000/key/generate)
  K=$(python3 -c 'import json;print(json.load(open("/tmp/body.json")).get("key",""))' 2>/dev/null); row "$n: make a key" "HTTP $c"
  row "$n: list models with that key" "HTTP $(code -H "Authorization: Bearer $K" localhost:4000/v1/models)"
  # what people do to "update": pull the same name again
  row "$n: docker pull says" "$(docker pull "$old" 2>&1 | grep -i '^Status' | cut -c1-120)"
  for new in ghcr.io/berriai/litellm:v1.114.2; do
    docker pull -q "$new" >/dev/null 2>&1
    if start "$new"; then row "then ${new##*/} on the same database" "starts, litellm $(ver), db $(db), user $(docker exec proxy id -u)"; else row "then ${new##*/} on the same database" "does not start"; docker logs --tail 40 proxy > "$OUT/$n-swap-failed.log" 2>&1; fi
    row "${new##*/}: list models with the old key" "HTTP $(code -H "Authorization: Bearer $K" localhost:4000/v1/models)"
  done
done
docker rm -f db proxy >/dev/null 2>&1; docker image prune -af >/dev/null 2>&1

# 5. pip: why does the proxy stop after another package takes LiteLLM back?
docker run --rm -v "$OUT:/out" python:3.12-slim bash -c '
  for p in "crewai[litellm]" "google-adk[extensions]" "instructor[litellm]"; do
    python -m venv /tmp/e && /tmp/e/bin/pip install -q -U pip >/dev/null 2>&1
    /tmp/e/bin/pip install -q --no-compile "litellm[proxy]" >/dev/null 2>&1; a=$(/tmp/e/bin/litellm --version 2>&1 | grep -oE "[0-9]+\.[0-9]+\.[0-9]+" | head -1)
    /tmp/e/bin/pip install --no-compile --progress-bar off "$p" > /tmp/o 2>&1; rc=$?
    echo "## $p after litellm[proxy] $a: exit $rc; pip says: $(grep -oE "Successfully uninstalled litellm-[0-9.]+" /tmp/o | head -1); now $(/tmp/e/bin/pip list 2>/dev/null | grep -E "^litellm " | tr -s " ")"
    cd /tmp; timeout 60 /tmp/e/bin/litellm --version > /tmp/v 2>&1; echo "litellm --version: exit $?, last line: $(grep -v "^ *$" /tmp/v | tail -1 | cut -c1-220)"
    timeout 60 /tmp/e/bin/litellm --model fake --port 4001 > /tmp/s 2>&1; echo "starting the proxy: exit $? (124 = still running after 60 s), last line: $(grep -v "^ *$" /tmp/s | tail -1 | cut -c1-220)"
    rm -rf /tmp/e
  done' > "$OUT/pip-downgrade.txt" 2>&1

cd "$OUT"; sha256sum tags.tsv old-names.tsv charts.txt swap.tsv pip-downgrade.txt > hashes.txt
date -u +"end %F %T UTC" >> when.txt; cat ./*.tsv ./*.txt
