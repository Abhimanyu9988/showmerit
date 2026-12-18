#!/usr/bin/env bash
# Which Docker images still carry a Node.js version with the JSON.parse bug (CVE-2026-143945)?
# Node.js says: 26.x up to 26.15.0 is affected, 26.15.1 is fixed, 24 and 22 are not affected.
# Reads version numbers only. Nothing here triggers the bug. Needs Docker. No cloud account.
set -uo pipefail
cd "$(dirname "$0")"
OUT=${OUT:-evidence/local}; mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd)
R=$OUT/results.tsv; printf 'group\timage\tnode\tv8\tverdict\tcreated\tdigest\n' >"$R"
exec > >(tee "$OUT/run.log") 2>&1
date -u +"start %FT%TZ"
BASE="node:26 node:26-slim node:26-alpine node:latest node:current node:lts node:lts-slim node:lts-alpine node:24 node:22 node:26.15.0 node:26.15.1
public.ecr.aws/docker/library/node:26 public.ecr.aws/lambda/nodejs:26 gcr.io/distroless/nodejs26-debian13 mcr.microsoft.com/devcontainers/javascript-node:26 cgr.dev/chainguard/node:latest cimg/node:current cimg/node:lts"
APPS="n8nio/n8n:latest ghost:latest nodered/node-red:latest directus/directus:latest verdaccio/verdaccio:latest louislam/uptime-kuma:2 mongo-express:latest actualbudget/actual-server:latest ghcr.io/gethomepage/homepage:latest
ghcr.io/umami-software/umami:latest rocket.chat:latest joplin/server:latest docmost/docmost:latest excalidraw/excalidraw-room:latest ghcr.io/open-webui/open-webui:main requarks/wiki:2 budibase/budibase:latest nocodb/nocodb:latest"
verdict() { # the rule on the Node.js page, nothing more
  local a b c; IFS=. read -r a b c <<<"${1#v}"
  case $a in 26) if [ "$b" -gt 15 ] || { [ "$b" -eq 15 ] && [ "${c%%-*}" -ge 1 ]; }; then echo fixed; else echo AFFECTED; fi;; ''|*[!0-9]*) echo unknown;; 27) echo check-by-hand;; *) echo not-affected;; esac; }
one() {
  local g=$1 i=$2 t p v="" x=""
  for t in 1 2 3; do timeout 400 docker pull -q "$i" >"$OUT/pull" 2>&1 && break; sleep $((t*8)); done
  if ! docker image inspect "$i" >/dev/null 2>&1; then printf '%s\t%s\t-\t-\tnot pulled: %s\t-\t-\n' "$g" "$i" "$(tail -1 "$OUT/pull" | cut -c1-120)" | tee -a "$R"; return; fi
  for p in node /usr/local/bin/node /usr/bin/node /nodejs/bin/node /var/lang/bin/node /opt/node/bin/node; do
    x=$(timeout 40 docker run --rm --network none --entrypoint "$p" "$i" -p 'process.version+" "+process.versions.v8' 2>/dev/null | tail -1)
    [[ $x =~ ^v[0-9]+\. ]] && break || x=""
  done
  v=${x%% *}
  if [ -z "$v" ]; then printf '%s\t%s\t-\t-\tno node found\t-\t-\n' "$g" "$i" | tee -a "$R"
  else printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$g" "$i" "$v" "${x##* }" "$(verdict "$v")" "$(docker image inspect -f '{{.Created}}' "$i" | cut -c1-19)" "$(docker image inspect -f '{{if .RepoDigests}}{{index .RepoDigests 0}}{{end}}' "$i" | cut -d@ -f2)" | tee -a "$R"; fi
  docker rmi -f "$i" >/dev/null 2>&1 || true; }
for i in $BASE; do one base "$i"; done
for i in $APPS; do one app "$i"; done
rm -f "$OUT/pull"; date -u +"end %FT%TZ"
echo "== affected today"; awk -F'\t' '$5=="AFFECTED"{print $2,$3,$6}' "$R"
cut -f1-5 "$R" | sha256sum | cut -c1-16
