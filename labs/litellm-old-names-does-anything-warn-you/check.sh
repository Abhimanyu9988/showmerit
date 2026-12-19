#!/usr/bin/env bash
# The images litellm-database and litellm-non_root stopped at 1.110.4, which is in the range of the advisories of 18 December 2026.
# Does anything tell you? Looks at (1) the tags of the fixed version, (2) the release notes of the fixed version,
# (3) Renovate, (4) two scanners' data. Versions and settings only, nothing here tries a bug.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
OUT=${OUT:-evidence/local}; case $OUT in /*) ;; *) OUT=$HERE/$OUT;; esac
mkdir -p "$OUT"; date -u +"start %F %T UTC" > "$OUT/when.txt"
one() { tr '\n' ' ' | tr -s ' ' | cut -c1-200; }

# 1. is the fixed version there under each name?
T=$OUT/tags.tsv; printf 'image\tanswer\n' > "$T"
for n in litellm litellm-database litellm-non_root; do for v in v1.110.4 v1.108.33 v1.112.9 v1.113.7 v1.114.1 v1.114.2; do
  if docker manifest inspect "ghcr.io/berriai/$n:$v" >/tmp/m 2>&1; then a=there; else a=$(one < /tmp/m); fi
  printf '%s\t%s\n' "$n:$v" "$a" >> "$T"
done; done

# 2. what the project's own release notes say about the old names
for v in v1.110.4 v1.111.0 v1.114.1 v1.114.2; do
  echo "## $v"; curl -fsS -m 30 -H "Authorization: Bearer ${GH_TOKEN:-}" "https://api.github.com/repos/BerriAI/litellm/releases/tags/$v" \
    | python3 -c 'import json,sys
for l in json.load(sys.stdin)["body"].splitlines():
    if "litellm-database" in l or "non_root" in l: print(l.strip()[:400])'
done > "$OUT/release-notes.txt" 2>&1

# 3. Renovate on a small repository: what does it offer?
W=$(mktemp -d); cd "$W"; git init -q .
cat > docker-compose.yml <<'C'
services:
  database-image:
    image: ghcr.io/berriai/litellm-database:v1.110.3
  database-newest:
    image: ghcr.io/berriai/litellm-database:v1.110.4
  nonroot-newest:
    image: ghcr.io/berriai/litellm-non_root:v1.110.4
  normal:
    image: ghcr.io/berriai/litellm:v1.110.4
C
mkdir chart; cat > chart/Chart.yaml <<'C'
apiVersion: v2
name: demo
version: 0.1.0
dependencies:
  - name: litellm-helm
    version: 1.110.4
    repository: oci://ghcr.io/berriai
C
echo '{"extends":["config:recommended"],"minimumReleaseAge":null}' > renovate.json
git add -A; git -c user.name=lab -c user.email=lab@example.com commit -qm lab
npx --yes renovate@latest --version > "$OUT/renovate-version.txt" 2>/dev/null
RENOVATE_CONFIG_FILE= LOG_LEVEL=debug LOG_FORMAT=json npx --yes renovate@latest --platform=local --dry-run=lookup --report-type=file --report-path="$W/report.json" > "$W/log.json" 2> "$W/err.txt"; echo "exit $?" >> "$OUT/when.txt"
python3 - "$W" "$OUT/renovate.tsv" <<'P'
import json, sys, os
w, out = sys.argv[1:]
rows = []
def walk(o):
    if isinstance(o, dict):
        if "depName" in o and "updates" in o:
            rows.append((o["depName"], o.get("currentValue") or "-", ", ".join(f"{u.get('updateType')} {u.get('newName','')} {u.get('newValue','')}".replace("  "," ") for u in o["updates"]) or "nothing", "; ".join(x.get("message","") for x in o.get("warnings", [])) or "-", str(o.get("deprecationMessage") or "-")[:150]))
        for v in o.values(): walk(v)
    elif isinstance(o, list):
        for v in o: walk(v)
src = "report"
try: walk(json.load(open(w + "/report.json")))
except Exception as e: src = f"no report ({type(e).__name__}), from the log"
if not rows:
    for l in open(w + "/log.json"):
        try: walk(json.loads(l))
        except Exception: pass
with open(out, "w") as f:
    f.write("name\tversion in the file\tRenovate offers\twarnings\tdeprecated\n")
    for r in sorted(set(rows)): f.write("\t".join(r) + "\n")
print(src, len(rows))
P
[ "$(wc -l < "$OUT/renovate.tsv")" -gt 1 ] || { tail -c 4000 "$W/log.json"; tail -c 2000 "$W/err.txt"; } > "$OUT/renovate-problem.txt"
cd "$HERE"

# 4. do the vulnerability lists know? OSV for the Python package, Grype for the image itself
python3 - > "$OUT/osv.txt" <<'P'
import json, urllib.request
five = ["GHSA-6g5v-v6mm-qqfv","GHSA-pr9m-xfj5-j534","GHSA-w3rf-r5cc-8jcg","GHSA-9wxp-g93x-vmcv","GHSA-p8hg-wgxh-3m7x"]
for v in ("1.110.4","1.114.2"):
    q = json.dumps({"version": v, "package": {"name": "litellm", "ecosystem": "PyPI"}}).encode()
    d = json.load(urllib.request.urlopen(urllib.request.Request("https://api.osv.dev/v1/query", data=q), timeout=60))
    ids = {i for x in d.get("vulns", []) for i in [x["id"], *x.get("aliases", [])]}
    print(v, "|", *[f"{g} {'yes' if g in ids else 'no'}" for g in five], sep="  ")
P
curl -fsSL -m 60 https://raw.githubusercontent.com/anchore/grype/main/install.sh | sh -s -- -b /tmp/bin >/dev/null 2>&1
/tmp/bin/grype version 2>/dev/null | grep -E '^(Version|Supported)' > "$OUT/grype-version.txt"
G=$OUT/grype.tsv; printf 'image\tLiteLLM version found\tof the five advisories\n' > "$G"
for i in litellm-database:main-stable litellm-non_root:main-stable litellm:v1.114.2; do
  /tmp/bin/grype "ghcr.io/berriai/$i" -o json > /tmp/g.json 2>/tmp/g.err
  python3 - "$i" >> "$G" <<'P'
import json, sys
five = ["GHSA-6g5v-v6mm-qqfv","GHSA-pr9m-xfj5-j534","GHSA-w3rf-r5cc-8jcg","GHSA-9wxp-g93x-vmcv","GHSA-p8hg-wgxh-3m7x"]
try:
    m = [x for x in json.load(open("/tmp/g.json"))["matches"] if x["artifact"]["name"] == "litellm"]
    ids = {i for x in m for i in [x["vulnerability"]["id"], *[r["id"] for r in x.get("relatedVulnerabilities", [])]]}
    print(sys.argv[1], ",".join(sorted({x["artifact"]["version"] for x in m})) or "no match", " ".join(g for g in five if g in ids) or "none", sep="\t")
except Exception as e: print(sys.argv[1], "error", type(e).__name__, sep="\t")
P
  docker image prune -af >/dev/null 2>&1
done
cd "$OUT"; sha256sum tags.tsv release-notes.txt renovate.tsv osv.txt grype.tsv > hashes.txt; date -u +"end %F %T UTC" >> when.txt; cat ./*.tsv ./*.txt
