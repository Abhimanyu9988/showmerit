#!/usr/bin/env bash
# Node.js 26.15.1 (CVE-2026-143945): which base images have it, and does a rebuild pick it up?
# Rule from the Node.js page: 26.x up to 26.15.0 is affected, 26.15.1 is fixed, 24 and 22 are not affected.
# Reads version numbers only. Nothing here triggers the bug. Needs Docker, curl, python3. No cloud account.
set -uo pipefail
cd "$(dirname "$0")"
OUT=${OUT:-evidence/local}; mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd)
R=$OUT/images.tsv; B=$OUT/rebuild.tsv; W=$(mktemp -d)
exec > >(tee "$OUT/run.log") 2>&1
date -u +"start %FT%TZ"; docker version -f 'docker {{.Server.Version}}'; docker buildx version; docker compose version
ver() { # image -> "v26.15.1", read from the binary itself
  local p x; for p in node /usr/local/bin/node /usr/bin/node /nodejs/bin/node /var/lang/bin/node /opt/node/bin/node; do
    x=$(timeout 60 docker run --rm --pull never --network none --entrypoint "$p" "$1" -p process.version 2>/dev/null | tail -1)
    [[ $x =~ ^v[0-9]+\. ]] && { echo "$x"; return; }; done; echo "-"; }
verdict() { local a b c; IFS=. read -r a b c <<<"${1#v}"
  case $a in 26) if [ "$b" -gt 15 ] || { [ "$b" -eq 15 ] && [ "${c%%-*}" -ge 1 ]; }; then echo fixed; else echo AFFECTED; fi;;
    22|24) echo not-affected;; *) echo look-by-hand;; esac; }

echo "== 1. images"
printf 'image\tnode\tverdict\tcreated\tdigest\n' >"$R"
for i in node:26 node:26-slim node:26-alpine node:26-trixie node:26-bookworm node:latest node:lts node:24 node:22 \
  node:26.15 node:26.14 node:26.13 \
  public.ecr.aws/docker/library/node:26 public.ecr.aws/lambda/nodejs:26 gcr.io/distroless/nodejs26-debian13 cgr.dev/chainguard/node:latest \
  mcr.microsoft.com/devcontainers/javascript-node:26 mcr.microsoft.com/devcontainers/javascript-node:latest mcr.microsoft.com/devcontainers/typescript-node:26 \
  cimg/node:current cimg/node:lts cimg/node:26.15 cimg/node:26.15.1; do
  for t in 1 2 3; do timeout 400 docker pull -q "$i" >"$W/pull" 2>&1 && break; sleep $((t*8)); done
  if docker image inspect "$i" >/dev/null 2>&1; then v=$(ver "$i")
    printf '%s\t%s\t%s\t%s\t%s\n' "$i" "$v" "$(verdict "$v")" "$(docker image inspect -f '{{.Created}}' "$i" | cut -c1-19)" "$(docker image inspect -f '{{if .RepoDigests}}{{index .RepoDigests 0}}{{end}}' "$i" | cut -d@ -f2)" | tee -a "$R"
  else printf '%s\t-\tnot pulled: %s\t-\t-\n' "$i" "$(tail -1 "$W/pull" | cut -c1-120)" | tee -a "$R"; fi
  docker rmi -f "$i" >/dev/null 2>&1
done

echo "== 2. an old node:26 is already on the machine: which command gets the fix?"
printf 'command\tnode in the result\n' >"$B"
mkdir -p "$W/app"; printf 'FROM node:26\nCMD ["node","--version"]\n' >"$W/app/Dockerfile"
printf 'services:\n  app:\n    build: .\n    image: app-compose\n' >"$W/app/compose.yaml"
old() { docker rm -f $(docker ps -aq) >/dev/null 2>&1; docker rmi -f node:26 app-test app-compose >/dev/null 2>&1; docker builder prune -af >/dev/null 2>&1
  docker pull -q node:26.15.0 >/dev/null && docker tag node:26.15.0 node:26; }
row() { printf '%s\t%s\n' "$1" "$2" | tee -a "$B"; }
old; row "before (docker run --pull never node:26)" "$(docker run --rm --pull never node:26 node --version)"
old; row "docker run node:26" "$(docker run --rm node:26 node --version 2>/dev/null)"
old; docker build -q -t app-test "$W/app" >/dev/null 2>&1; row "docker build" "$(docker run --rm --pull never app-test)"
old; docker build -q --no-cache -t app-test "$W/app" >/dev/null 2>&1; row "docker build --no-cache" "$(docker run --rm --pull never app-test)"
old; (cd "$W/app" && docker compose up -d --build >/dev/null 2>&1); row "docker compose up --build" "$(docker run --rm --pull never app-compose)"
old; (cd "$W/app" && docker compose build --pull >/dev/null 2>&1); row "docker compose build --pull" "$(docker run --rm --pull never app-compose)"
old; docker build -q --pull -t app-test "$W/app" >/dev/null 2>&1; row "docker build --pull" "$(docker run --rm --pull never app-test)"
# a container that was already running keeps its old version when a new image is pulled
old; docker run -d --name live node:26 sleep 600 >/dev/null; docker pull -q node:26 >/dev/null
row "running container after docker pull" "$(docker exec live node --version)"
docker restart -t 1 live >/dev/null; row "the same container after docker restart" "$(docker exec live node --version)"; docker rm -f live >/dev/null

echo "== 3. Node.js release list"
curl -fsS --retry 3 https://nodejs.org/dist/index.json -o "$W/index.json" && python3 - "$W/index.json" <<'P' | tee "$OUT/index.tsv"
import json,sys
print("version\tdate\tsecurity")
for r in json.load(open(sys.argv[1])):
    if r["version"].startswith("v26.1") and int(r["version"].split(".")[1])>=13: print(r["version"],r["date"],str(r["security"]).lower(),sep="\t")
P

echo "== 4. Node.js 26 already on this GitHub runner"
{ echo "runner image: ${ImageOS:-none} ${ImageVersion:-}"; ls "${RUNNER_TOOL_CACHE:-/opt/hostedtoolcache}/node" 2>/dev/null | grep '^26' || echo "no 26.x in the tool cache"; } | tee "$OUT/runner.txt"
rm -rf "$W"; date -u +"end %FT%TZ"
echo "== hash of versions: $( (cut -f1-3 "$R"; cat "$B" "$OUT/index.tsv" "$OUT/runner.txt") | sha256sum | cut -c1-16)"
