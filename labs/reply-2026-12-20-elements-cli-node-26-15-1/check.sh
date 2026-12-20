#!/usr/bin/env bash
# elements-cli's image has Node.js 26.14.0 (CVE-2026-143945, fixed in 26.15.1). Its Dockerfile says node:26-alpine.
# Does building the same release again pick up the fixed Node.js? Reads versions and serves one small API page,
# no exploit code. Needs Docker, git, curl, jq. Question: github.com/skriptfabrik/elements-cli/issues/245
set -euo pipefail
cd "$(dirname "$0")"
OUT=${OUT:-evidence/local}; mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd)
R=$OUT/results.tsv; : >"$R"; : >"$OUT/images.txt"
exec > >(tee "$OUT/run.log") 2>&1
date -u +"start %FT%TZ"; docker version -f 'docker {{.Server.Version}}'
row() { printf '%s\t%s\t%s\n' "$1" "$2" "$3" | tee -a "$R"; }
pull() { local t; for t in 1 2 3 4 5; do docker pull -q "$1" >/dev/null && break; [ $t = 5 ] && exit 1; sleep $((t*10)); done
  docker image inspect -f "$1 {{index .RepoDigests 0}} created {{.Created}}" "$1" | tee -a "$OUT/images.txt"; }
REPO=https://github.com/skriptfabrik/elements-cli.git; REL=0.5.36
W=$(mktemp -d); trap 'docker rm -f el >/dev/null 2>&1 || true' EXIT
cat >"$W/openapi.json" <<'J'
{"openapi":"3.1.0","info":{"title":"Lab Pets","version":"1.0.0"},"paths":{"/pets":{"get":{"summary":"List pets","responses":{"200":{"description":"ok"}}}}}}
J
facts() { # image, label: versions, then serve the page
  row "$2" node "$(docker run --rm --entrypoint node "$1" -v)"
  docker rm -f el >/dev/null 2>&1 || true
  docker run -d --name el -p 8000:8000 -v "$W/openapi.json:/data/openapi.json:ro" -w /data "$1" preview openapi.json >/dev/null
  local c=000; for _ in $(seq 20); do c=$(curl -s -o "$W/page" -w '%{http_code}' --max-time 5 http://localhost:8000/ || true); [ "$c" = 200 ] && break; sleep 2; done
  row "$2" page "$c"; row "$2" page_is_elements "$(grep -qi 'elements-api' "$W/page" && echo yes || echo no)"
  row "$2" api_file "$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 http://localhost:8000/openapi.json || true)"
  docker logs el 2>&1 | tail -5; docker rm -f el >/dev/null; }
build() { # dir, tag, label, log
  if docker build --pull --no-cache --progress=plain -t "$2" "$1" >"$OUT/$4" 2>&1; then row "$3" build ok; return 0
  else row "$3" build failed; row "$3" error "$(grep -oE 'EBADDEVENGINES' "$OUT/$4" | head -1)"
    row "$3" message "$(grep -oE 'Invalid semver version "[^"]+" does not match "[^"]+" for "runtime"' "$OUT/$4" | head -1)"; return 0; fi; }

echo "== 1. The published image and the base image today"
pull skriptfabrik/elements-cli:latest; pull skriptfabrik/elements-cli:$REL; pull node:26-alpine
row "node:26-alpine" node "$(docker run --rm node:26-alpine node -v)"; row "node:26-alpine" npm "$(docker run --rm node:26-alpine npm -v)"
facts skriptfabrik/elements-cli:latest "published latest"
row "published $REL" node "$(docker run --rm --entrypoint node skriptfabrik/elements-cli:$REL -v)"

echo "== 2. Build the release and the main branch as they are"
git clone -q --depth 1 -b $REL $REPO "$W/rel"; git clone -q --depth 1 $REPO "$W/main"
git -C "$W/main" log -1 --format='main is %H %cI' | tee -a "$OUT/images.txt"
for b in rel main; do row "$b" devEngines "$(jq -c .devEngines.runtime "$W/$b/package.json")"; build "$W/$b" el:$b "$b as it is" build-$b.log; done

echo "== 3. The same with that one version changed to 26.15.1"
for b in rel main; do
  sed -i -E '/"devEngines"/,$ s/"version": "26\.[0-9]+\.[0-9]+"/"version": "26.15.1"/' "$W/$b/package.json"
  git -C "$W/$b" diff -U0 | tee "$OUT/change-$b.diff"
  build "$W/$b" el:$b-fixed "$b, 26.15.1" build-$b-fixed.log
  facts el:$b-fixed "$b, 26.15.1"; done

echo "== 4. Without waiting: the published npm package on the current base image"
mkdir "$W/own"; printf 'FROM node:26-alpine\nRUN npm install -g @skriptfabrik/elements-cli@%s\nWORKDIR /data\nENV ELEMENTS_HOSTNAME=0.0.0.0\nENTRYPOINT ["elements"]\n' $REL | tee "$W/own/Dockerfile" "$OUT/own.Dockerfile"
build "$W/own" el:own "own image from npm" build-own.log; facts el:own "own image from npm"
date -u +"end %FT%TZ"; sha256sum "$R"
