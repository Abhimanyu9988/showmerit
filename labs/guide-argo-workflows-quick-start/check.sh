#!/usr/bin/env bash
# Follows Argo Workflows' "Quick Start" page word for word, in order, on a throwaway kind cluster: pick the version,
# create the namespace and apply quick-start-minimal.yaml, install the CLI (the page sends you to the GitHub Releases
# page; we run that release's own "Linux" CLI block), submit hello-world with --watch, argo list, argo get @latest,
# argo logs @latest, then the UI part: port-forward and open https://localhost:2746 (and check that http fails, as
# the page says).
# Guide: https://argo-workflows.readthedocs.io/en/latest/quick-start/ (live page read 31 Dec 2026, same 7 code blocks
#   as the source). Source: argoproj/argo-workflows main, docs/quick-start.md blob 62f4b79 and
#   docs/walk-through/argo-cli.md blob 55eb3a4, read 31 Dec 2026 from raw.githubusercontent.com. Copies in guide-as-read/.
# blocks.py [ours] cuts the ```bash blocks into single files; each runs as written. Anything marked [ours] is not in
# the guide: the kind cluster; putting in for "vX.Y.Z" the release GitHub marks Latest (the page says "modify the
# command below"); reading the release notes through the API; a 300 s cap per command; running the port-forward in
# the background; curl in place of the browser; reading what is on the cluster; the clean-up. No cloud, no secrets.
set -uo pipefail
cd "$(dirname "$0")"; HERE=$PWD
OUT=${OUT:-evidence/local}; mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd)
exec > >(tee "$OUT/run.log") 2>&1
printf 'step\tcommand\texit\tguide_says\twhat_happened\n' > "$OUT/steps.tsv"
for t in docker kind kubectl curl python3 gunzip; do command -v $t >/dev/null || { echo "LAB INCOMPLETE: missing $t"; exit 1; }; done

CMDS=$(mktemp -d)
python3 blocks.py guide-as-read/quick-start.md "$CMDS" qs | tee "$OUT/commands.tsv"
[ "$(wc -l < "$OUT/commands.tsv")" = 7 ] || { echo "LAB INCOMPLETE: expected 7 blocks on the page"; exit 1; }

# [ours] the version: the release GitHub marks Latest, and its notes (the page's CLI link goes to the Releases page)
AUTH=(); [ -n "${GITHUB_TOKEN:-}" ] && AUTH=(-H "Authorization: Bearer $GITHUB_TOKEN")
curl -sSf "${AUTH[@]}" https://api.github.com/repos/argoproj/argo-workflows/releases/latest > "$OUT/release-latest.json" \
  || { echo "LAB INCOMPLETE: release lookup failed"; exit 1; }
TAG=$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["tag_name"])' "$OUT/release-latest.json")
python3 -c 'import json,sys; r=json.load(open(sys.argv[1])); print(r["tag_name"], r["published_at"], "prerelease="+str(r["prerelease"])); open(sys.argv[2],"w").write(r["body"])' \
  "$OUT/release-latest.json" "$OUT/release-notes.md"
echo "[ours] version picked: $TAG"
python3 blocks.py "$OUT/release-notes.md" "$CMDS" cli Linux | tee -a "$OUT/commands.tsv" \
  || { echo "LAB INCOMPLETE: no Linux CLI block in the $TAG release notes"; exit 1; }
sed -i "s/vX\.Y\.Z/$TAG/" "$CMDS/qs1.sh"   # [ours] the page says to modify this line

one() { tr '\n' ' ' | tr -s ' ' | cut -c1-600; }
show() { echo; echo "## $1 ($(date -u +%T))"; sed 's/^/$ /' "$CMDS/$1.sh"; }
run() { show "$1"; timeout 300 bash "$CMDS/$1.sh" > "$OUT/$1.txt" 2>&1; RC=$?; cat "$OUT/$1.txt"; echo "[exit $RC]"; }
# src: a block that sets a variable or installs into this shell runs here, as in a reader's terminal
src() { show "$1"; . "$CMDS/$1.sh" > "$OUT/$1.txt" 2>&1; RC=$?; cat "$OUT/$1.txt"; echo "[exit $RC]"; }
note() { printf '%s\t%s\t%s\t%s\t%s\n' "$1" "$(grep -v '^#' "$CMDS/$1.sh" 2>/dev/null | grep . | head -1 || echo "$1")" "$2" "$3" "$4" >> "$OUT/steps.tsv"
  echo "-> guide says: $3"; echo "-> happened:   $4"; }
said() { one < "$OUT/$1.txt"; }

echo "guide: https://argo-workflows.readthedocs.io/en/latest/quick-start/"
echo "read: 2026-12-31, argoproj/argo-workflows main, docs/quick-start.md blob 62f4b79, docs/walk-through/argo-cli.md blob 55eb3a4"
echo "run started $(date -u +%FT%TZ)"
{ kind version; kubectl version --client; docker version --format 'docker {{.Server.Version}}'; . /etc/os-release; echo "$PRETTY_NAME"; uname -m; echo "cpus $(nproc)"; free -g | head -2; echo "argo workflows release: $TAG"; } 2>&1 | tee "$OUT/versions.txt"

echo; echo "## [ours] kind create cluster"
kind create cluster || { echo "LAB INCOMPLETE: no cluster"; exit 1; }
kubectl wait --for=condition=Ready node --all --timeout=180s
WORK=$(mktemp -d); cd "$WORK"

# ---------- Install Argo Workflows
src qs1; note qs1 "$RC" 'ARGO_WORKFLOWS_VERSION set (we put in the Latest release)' "exit $RC; ARGO_WORKFLOWS_VERSION=${ARGO_WORKFLOWS_VERSION:-unset}"
src qs2; note qs2 "$RC" 'namespace argo created and the quick-start manifest applied' "exit $RC; $(grep -c . "$OUT/qs2.txt") lines; $(grep -iE 'error|unable' "$OUT/qs2.txt" | head -3 | one)"
kubectl get crd -o name | grep argoproj.io | tee "$OUT/crds.txt"
kubectl -n argo get deploy -o jsonpath='{range .items[*]}{.metadata.name}={.spec.template.spec.containers[*].image}{"\n"}{end}' 2>&1 | tee -a "$OUT/versions.txt"
kubectl -n argo get deploy argo-server -o jsonpath='{.spec.template.spec.containers[0].args}' > "$OUT/server-args.txt" 2>&1; echo; cat "$OUT/server-args.txt"; echo

# ---------- Install the CLI (the release's Linux block)
src cli1; CRC=$RC
if [ $CRC -ne 0 ] && grep -qi 'permission denied' "$OUT/cli1.txt"; then   # [ours] a runner's /usr/local/bin may need sudo
  echo "[ours] mv was refused; same block again with sudo on the mv line only"
  sed 's#^mv #sudo mv #' "$CMDS/cli1.sh" > "$CMDS/cli1s.sh"; show cli1s; (cd "$(mktemp -d)" && . "$CMDS/cli1s.sh") > "$OUT/cli1s.txt" 2>&1; RC=$?; cat "$OUT/cli1s.txt"
  note cli1s "$RC" '(ours, sudo mv) the CLI is installed and argo version prints it' "exit $RC; $(said cli1s)"
fi
note cli1 "$CRC" 'the CLI is installed; argo version prints the version' "exit $CRC; $(said cli1)"
command -v argo >/dev/null || { echo "LAB INCOMPLETE: no argo CLI"; kind delete cluster; exit 1; }
argo version 2>&1 | tee -a "$OUT/versions.txt"

# ---------- Submit via the CLI
curl -sSL https://raw.githubusercontent.com/argoproj/argo-workflows/main/examples/hello-world.yaml > "$OUT/hello-world.yaml"   # [ours] keep what was submitted
T0=$(date +%s); run qs3; T1=$(date +%s)
note qs3 "$RC" 'watches the workflow as it runs and reports whether it succeeds; the watch stops when it completes' \
  "exit $RC after $((T1-T0)) s; last lines: $(grep -E 'Status:|STEP|hello-world' "$OUT/qs3.txt" | tail -4 | one)"
run qs4; note qs4 "$RC" 'lists the Workflows; name hello-world- plus random characters' "exit $RC; $(said qs4)"
run qs5; note qs5 "$RC" 'details of the latest run, the same information as shown at submit' "exit $RC; $(grep -E '^(Name|Status|Duration):' "$OUT/qs5.txt" | one)"
# [ours] compare argo get with the end of the watch output, field by field
for f in Name Namespace Status Duration; do
  a=$(grep -E "^$f:" "$OUT/qs3.txt" | tail -1 | tr -s ' '); b=$(grep -E "^$f:" "$OUT/qs5.txt" | tr -s ' ')
  echo "$f | watch: ${a:-none} | get: ${b:-none}"; done | tee "$OUT/get-vs-watch.txt"
run qs6; note qs6 "$RC" 'the logs of the workflow run' "exit $RC; $(said qs6)"
kubectl -n argo get wf -o wide 2>&1 | tee "$OUT/workflows.txt"

# ---------- Submit via the UI (the parts curl can do)
show qs7; echo "[ours] runs in the background, as in its own terminal"
bash "$CMDS/qs7.sh" > "$OUT/qs7.txt" 2>&1 & PF=$!
kubectl -n argo rollout status deploy/argo-server --timeout=180s 2>&1 | tee "$OUT/server-ready.txt"   # [ours] only shows when it was ready
sleep 5
H1=$(curl -sk -m 10 -o "$OUT/ui-https.body" -w '%{http_code}' https://localhost:2746/)
note qs7 - 'navigate to https://localhost:2746: the UI, after a TLS warning for the self-signed certificate' \
  "port-forward $(kill -0 $PF 2>/dev/null && echo running || echo stopped) ($(head -c 200 "$OUT/qs7.txt" | one)); GET https (-k) -> $H1 ($(grep -o '<title>[^<]*' "$OUT/ui-https.body"))"
curl -sv -m 10 -o /dev/null https://localhost:2746/ > "$OUT/ui-tls.txt" 2>&1; TLSRC=$?
note qs7-tls "$TLSRC" 'a TLS error because the certificate is self-signed' "curl without -k: exit $TLSRC; $(grep -iE 'certificate|SSL' "$OUT/ui-tls.txt" | head -2 | one)"
H2=$(curl -s -m 10 -o "$OUT/ui-http.body" -w '%{http_code}' http://localhost:2746/); HRC=$?
note qs7-http "$HRC" 'http (not https) results in a server-side error' "GET http -> $H2 (curl exit $HRC; body: $(head -c 200 "$OUT/ui-http.body" | one))"
# [ours] the UI's own API, as the browser would call it after the TLS click: list workflows, then what "+ Create" sends
L1=$(curl -sk -m 10 -o "$OUT/api-list.json" -w '%{http_code}' https://localhost:2746/api/v1/workflows/argo)
note ui-ours-list - '(ours) the UI can read workflows without a login (quick-start auth)' "GET /api/v1/workflows/argo -> $L1; $(grep -o '"name":"hello-world-[a-z0-9]*"' "$OUT/api-list.json" | head -2 | one)"
echo "Not checked as meant: the '+ Submit New Workflow' / 'Edit using full workflow options' / '+ Create' clicks (browser only)."

echo; argo version 2>&1 | tee -a "$OUT/versions.txt"
kubectl version 2>&1 | tee -a "$OUT/versions.txt"
kubectl -n argo get pods -o wide 2>&1 | tee "$OUT/argo-pods.txt"
echo; echo "## [ours] clean-up"
kill $PF 2>/dev/null
kind delete cluster
echo "run finished $(date -u +%FT%TZ)"
cat "$OUT/steps.tsv"
