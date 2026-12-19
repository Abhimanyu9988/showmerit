#!/usr/bin/env bash
# CVE-2026-143945: which Node.js is inside CircleCI's images, `cimg/node:lts` and the `-node` variants of the others?
# Rule from the Node.js page: 26.x up to 26.15.0 is affected, 26.15.1 is fixed, 24 and 22 are not affected.
# Reads version numbers only. Nothing here triggers the bug. Needs Docker, curl, python3. No cloud account.
set -uo pipefail
cd "$(dirname "$0")"
OUT=${OUT:-evidence/local}; mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd)
R=$OUT/images.tsv; W=$(mktemp -d); T0=$SECONDS
exec > >(tee "$OUT/run.log") 2>&1
date -u +"start %FT%TZ"; docker version -f 'docker {{.Server.Version}}'

echo "== 1. the lts line in CircleCI's own ALIASES file"
curl -fsS --retry 3 https://raw.githubusercontent.com/CircleCI-Public/cimg-node/main/ALIASES | tee "$OUT/aliases.txt"; echo

echo "== 2. newest -node tags per image (Docker Hub, by last push)"
python3 - "$OUT/tags.tsv" <<'P'
import json,re,sys,time,urllib.request
def get(u):
    for t in range(4):
        try: return json.load(urllib.request.urlopen(u,timeout=30))
        except Exception as e: err=e; time.sleep(5*(t+1))
    print("not read:",u,err); return {}
rows=[]
for repo in "python go php openjdk ruby rust elixir android clojure deploy".split():
    d=get(f"https://hub.docker.com/v2/repositories/cimg/{repo}/tags?page_size=100&name=-node&ordering=last_updated")
    tags=[(x["name"],x["last_updated"][:10]) for x in d.get("results",[])]
    # short tags (3.14-node) move with every patch release, so they are what a config usually names
    short=[t for t in tags if re.fullmatch(r"v?\d+\.\d+-node",t[0])]
    if not short: short=[t for t in tags if re.fullmatch(r"v?[\d.]+-node",t[0])]
    print(repo,"tags seen",len(tags),"picked",short[:2])
    rows+=[(f"cimg/{repo}:{n}",u) for n,u in short[:2]]
open(sys.argv[1],"w").write("".join(f"{a}\t{b}\n" for a,b in rows))
P

ver() { timeout 60 docker run --rm --pull never --network none --entrypoint bash "$1" -lc 'node -p process.version' 2>/dev/null | tail -1; }
verdict() { local a b c; IFS=. read -r a b c <<<"${1#v}"
  case $a in 26) if [ "$b" -gt 15 ] || { [ "$b" -eq 15 ] && [ "${c%%-*}" -ge 1 ]; }; then echo fixed; else echo AFFECTED; fi;;
    22|24) echo not-affected;; *) echo look-by-hand;; esac; }
echo "== 3. Node.js inside"
printf 'image\tnode\tverdict\tcreated\tdigest\n' >"$R"
for i in cimg/node:lts cimg/node:current cimg/node:lts-browsers mcr.microsoft.com/devcontainers/javascript-node:26 mcr.microsoft.com/devcontainers/typescript-node:26 $(cut -f1 "$OUT/tags.tsv"); do
  [ $((SECONDS-T0)) -gt 1440 ] && { printf '%s\t-\tskipped, out of time\t-\t-\n' "$i" | tee -a "$R"; continue; }
  for t in 1 2 3; do timeout 400 docker pull -q "$i" >"$W/pull" 2>&1 && break; sleep $((t*8)); done
  if docker image inspect "$i" >/dev/null 2>&1; then v=$(ver "$i"); v=${v:--}
    printf '%s\t%s\t%s\t%s\t%s\n' "$i" "$v" "$(verdict "$v")" "$(docker image inspect -f '{{.Created}}' "$i" | cut -c1-19)" "$(docker image inspect -f '{{if .RepoDigests}}{{index .RepoDigests 0}}{{end}}' "$i" | cut -d@ -f2)" | tee -a "$R"
  else printf '%s\t-\tnot pulled: %s\t-\t-\n' "$i" "$(tail -1 "$W/pull" | cut -c1-120)" | tee -a "$R"; fi
  docker rmi -f "$i" >/dev/null 2>&1
done
sha256sum "$R"; date -u +"end %FT%TZ"
