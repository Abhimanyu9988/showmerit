#!/usr/bin/env bash
# You went to LiteLLM 1.114.2, want to go back, and still want December's fixes: does an older fixed version start on
# a database that 1.114.2 has already used, and do your keys still work?
# Versions and settings only. Nothing here tries any of the bugs. The keys below are made up for this run.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
OUT=${OUT:-evidence/local}; case $OUT in /*) ;; *) OUT=$HERE/$OUT;; esac
mkdir -p "$OUT"; date -u +"start %F %T UTC" > "$OUT/when.txt"
cat > /tmp/config.yaml <<'C'
model_list:
  - model_name: fake
    litellm_params: {model: openai/fake, api_key: not-a-key, api_base: "http://127.0.0.1:9", mock_response: "hello from the mock"}
C
chmod 644 /tmp/config.yaml
R=$OUT/rollback.tsv; printf 'path\tstep\tresult\n' > "$R"; row() { printf '%s\t%s\t%s\n' "$P" "$1" "$2" | tee -a "$R"; }
MK=sk-lab-$(head -c 12 /dev/urandom | od -An -tx1 | tr -d ' \n'); SALT=sk-salt-lab
REPO=ghcr.io/berriai/litellm
start() {
  docker rm -f proxy >/dev/null 2>&1; docker pull -q "$1" >/dev/null 2>&1
  docker run -d --name proxy --network lab -p 4000:4000 -v /tmp/config.yaml:/app/config.yaml:ro \
    -e DATABASE_URL=postgresql://llm:llm@db:5432/llm -e LITELLM_MASTER_KEY="$MK" -e LITELLM_SALT_KEY="$SALT" "$1" --config /app/config.yaml --port 4000 >/dev/null
  for i in $(seq 1 80); do curl -fsS -m 3 localhost:4000/health/readiness >/tmp/ready.json 2>/dev/null && return 0; [ "$(docker inspect -f '{{.State.Running}}' proxy)" = true ] || return 1; sleep 3; done; return 1; }
ver() { docker exec proxy sh -c 'for p in /app/.venv/bin/python python3 python; do $p -c "import importlib.metadata as m; print(m.version(\"litellm\"))" 2>/dev/null && exit 0; done' | tail -1; }
code() { curl -s -m 30 -o /tmp/body.json -w '%{http_code}' -H 'Content-Type: application/json' "$@"; }
use() { # key, label
  row "$2: list models" "HTTP $(code -H "Authorization: Bearer $1" localhost:4000/v1/models)"
  row "$2: chat through the mock" "HTTP $(code -H "Authorization: Bearer $1" -d '{"model":"fake","messages":[{"role":"user","content":"hi"}]}' localhost:4000/v1/chat/completions)"; }
step() { # image, short name
  if start "$1"; then row "$2 starts" "yes, litellm $(ver), db $(python3 -c 'import json;print(json.load(open("/tmp/ready.json")).get("db"))')"; else row "$2 starts" "no"; fi
  docker logs proxy 2>&1 | grep -iE 'prisma|migrat|P[0-9]{4}|drift|error' | sort | uniq -c | sort -rn | head -15 | cut -c1-260 > "$OUT/log-$(echo "$P-$2" | tr -c 'a-zA-Z0-9.\n' '-').txt"; }
newkey() { code -H "Authorization: Bearer $MK" -d "{\"key_alias\":\"$1\"}" localhost:4000/key/generate >/tmp/c; KEY=$(python3 -c 'import json;print(json.load(open("/tmp/body.json")).get("key",""))' 2>/dev/null); row "make a key here" "HTTP $(cat /tmp/c)"; }
docker network create lab >/dev/null

docker pull -q $REPO:lts >/dev/null 2>&1 && docker run --rm --network none --entrypoint sh $REPO:lts -c 'for p in /app/.venv/bin/python python3; do $p -c "import importlib.metadata as m; print(\"tag lts:\", m.version(\"litellm\"))" 2>/dev/null && exit 0; done' > "$OUT/lts.txt" 2>&1 || echo "tag lts: not there" > "$OUT/lts.txt"

for back in v1.113.7 v1.112.9 v1.108.33; do
  P="1.114.2 to ${back#v}"
  docker rm -f db proxy >/dev/null 2>&1
  docker run -d --name db --network lab -e POSTGRES_USER=llm -e POSTGRES_PASSWORD=llm postgres:17-alpine >/dev/null; sleep 8
  # the way most people got here: an older version first, then the fix
  step ghcr.io/berriai/litellm-database:v1.110.4 "1.110.4"; newkey old; K1=$KEY; use "$K1" "key from 1.110.4"
  step $REPO:v1.114.2 "1.114.2"; use "$K1" "key from 1.110.4"; newkey new; K2=$KEY
  step $REPO:$back "${back#v}"; use "$K1" "key from 1.110.4"; use "$K2" "key from 1.114.2"; newkey after; use "$KEY" "key made after going back"
  step $REPO:v1.114.2 "1.114.2 again"; use "$KEY" "key made after going back"
  docker image rm -f $REPO:$back >/dev/null 2>&1
done
docker rm -f db proxy >/dev/null 2>&1
cd "$OUT"; sha256sum rollback.tsv lts.txt > hashes.txt; date -u +"end %F %T UTC" >> when.txt; cat ./*
