#!/usr/bin/env bash
# CVE-2026-143945: which Node.js is inside CircleCI's images, `cimg/node:lts` and the `-node` variants of the others?
# Rule from the Node.js page: 26.x up to 26.15.0 is affected, 26.15.1 is fixed, 24 and 22 are not affected.
# Reads version numbers only. Nothing here triggers the bug. Needs Docker, curl, python3. No cloud account.
set -uo pipefail
cd "$(dirname "$0")"
HERE=$PWD; OUT=${OUT:-evidence/local}; mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd)
R=$OUT/images.tsv; W=$(mktemp -d); T0=$SECONDS
exec > >(tee "$OUT/run.log") 2>&1
date -u +"start %FT%TZ"; docker version -f 'docker {{.Server.Version}}'

echo "== 1. the lts line in CircleCI's own ALIASES file"
curl -fsS --retry 3 https://raw.githubusercontent.com/CircleCI-Public/cimg-node/main/ALIASES | tee "$OUT/aliases.txt"; echo

# The tags CircleCI's own rebuild pull requests of 18 Dec name, as the short tags a config uses, and the images built on them.
TAGS="cimg/node:lts cimg/node:lts-browsers cimg/node:current cimg/node:26.15.1
cimg/python:3.15-node cimg/python:3.14-node cimg/python:3.14-browsers cimg/go:1.27-node cimg/go:1.26-node
cimg/php:8.6-node cimg/php:8.5-node cimg/php:8.4-node cimg/php:8.3-node cimg/php:8.2-node
cimg/openjdk:27.0-node cimg/openjdk:25.0-node cimg/openjdk:21.0-node cimg/openjdk:17.0-node cimg/openjdk:11.0-node cimg/openjdk:8.0-node
cimg/ruby:4.0-node cimg/ruby:3.4-node cimg/ruby:3.3-node cimg/rust:1.100-node cimg/android:2026.12-node
cimg/deploy:2026.12-node cimg/aws:2026.11 cimg/gcp:2026.11 cimg/azure:2026.11
mcr.microsoft.com/devcontainers/javascript-node:26 mcr.microsoft.com/devcontainers/typescript-node:26"

ver() { timeout 60 docker run --rm --pull never --network none --entrypoint bash "$1" -lc 'node -p process.version' 2>/dev/null | tail -1; }
verdict() { local a b c; IFS=. read -r a b c <<<"${1#v}"
  case $a in 26) if [ "$b" -gt 15 ] || { [ "$b" -eq 15 ] && [ "${c%%-*}" -ge 1 ]; }; then echo fixed; else echo AFFECTED; fi;;
    22|24) echo not-affected;; *) echo look-by-hand;; esac; }
echo "== 2. Node.js inside"
printf 'image\tnode\tverdict\tcreated\tdigest\n' >"$R"
for i in $TAGS; do
  [ $((SECONDS-T0)) -gt 1440 ] && { printf '%s\t-\tskipped, out of time\t-\t-\n' "$i" | tee -a "$R"; continue; }
  for t in 1 2 3; do timeout 400 docker pull -q "$i" >"$W/pull" 2>&1 && break; sleep $((t*8)); done
  if docker image inspect "$i" >/dev/null 2>&1; then v=$(ver "$i"); v=${v:--}
    printf '%s\t%s\t%s\t%s\t%s\n' "$i" "$v" "$(verdict "$v")" "$(docker image inspect -f '{{.Created}}' "$i" | cut -c1-19)" "$(docker image inspect -f '{{if .RepoDigests}}{{index .RepoDigests 0}}{{end}}' "$i" | cut -d@ -f2)" | tee -a "$R"
  else printf '%s\t-\tnot pulled: %s\t-\t-\n' "$i" "$(tail -1 "$W/pull" | cut -c1-120)" | tee -a "$R"; fi
  docker rmi -f "$i" >/dev/null 2>&1
done
echo "== 3. step.sh: 26.15.1 over the old one"
for i in cimg/python:3.14-node cimg/php:8.5-node cimg/openjdk:21.0-node cimg/ruby:3.4-node cimg/go:1.27-node cimg/node:lts; do
  docker pull -q "$i" >/dev/null 2>&1
  echo "-- $i"; timeout 200 docker run --rm --pull never -v "$HERE/step.sh:/step.sh:ro" --entrypoint bash "$i" -l /step.sh 2>&1 | tail -4; docker rmi -f "$i" >/dev/null 2>&1
done | tee "$OUT/workaround.txt"
cd "$OUT"; sha256sum images.tsv workaround.txt aliases.txt; date -u +"end %FT%TZ"
