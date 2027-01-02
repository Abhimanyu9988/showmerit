#!/usr/bin/env bash
# Follows Ray's "RayCluster Quickstart" word for word, in order, on a throwaway kind cluster on the runner:
# Step 1 kind cluster, Step 2 the KubeRay operator by the page it links to ("KubeRay Operator Installation", Method 1
# Helm, then its Step 3 check), Step 3 the sample RayCluster, Step 4 Method 1 (exec into the head pod) and Method 2
# (port-forward, ray job submit), Step 5 the dashboard, Step 6 clean-up. Then, as a side route, the operator page's
# Method 2 (Kustomize) on a second kind cluster made with the same page's Step 1.
# Guide: https://docs.ray.io/en/latest/kuberay/getting-started/raycluster-quick-start.html and
#   https://docs.ray.io/en/latest/kuberay/getting-started/operator-installation.html, the published pages (footer
#   "Ray 2.61.0"; the old address .../cluster/kubernetes/getting-started/raycluster-quick-start.html redirects there),
#   read 2 Jan 2027. pre2md.py [ours] cut their code blocks from the live HTML into guide-as-read/live/*.md (HTML kept).
#   The source on ray-project/ray master da02640 (31 Dec 2026, not yet published) differs only in versions (1.8.0 for
#   1.7.0) and in the Kustomize block (apply -k with a kustomization file, for create -k); copies in
#   guide-as-read/master-da02640/. Those master blocks run only in the [ours] preview at the end.
# Pages it sends you to, also run as written: the Ray Jobs quickstart's Setup block (pip install "ray[default]"),
#   doc/source/cluster/running-applications/job-submission/quickstart.md blob f744d30, because `ray job submit` needs
#   the ray CLI and the quickstart names no other way to get it; kind's Quick Start, "Installing From Release Binaries",
#   Linux (kubernetes-sigs/kind main site/content/docs/user/quick-start.md blob de46b39), with {{< stableVersion >}}
#   as the live page shows it. Helm (>= v3.4) and kubectl (>= 1.23) are already on the runner ("if needed").
# blocks.py [ours] cuts the code blocks from the copies in guide-as-read/; each runs as written. Anything marked [ours]
# is not in the guide: reading versions; a 600 s cap per command; waiting for the operator before Step 3 (the page:
# "Once the KubeRay operator is running"); showing Step 3's two commands at once and again after the pods are Ready
# (the page: "Wait for the pods to reach Running state"); a file that carries HEAD_POD from one block to the next (one
# shell for the reader); for Step 5, reading the dashboard and its jobs API with curl instead of a browser; if a step
# leaves us with no way on, one fallback named where it happens; the workarounds w1 to w3 and the master preview
# (marked where they run). No cloud, no secrets.
set -uo pipefail
cd "$(dirname "$0")"; HERE=$PWD
OUT=${OUT:-evidence/local}; mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd)
exec > >(tee "$OUT/run.log") 2>&1
printf 'step\tcommand\texit\tguide_says\twhat_happened\n' > "$OUT/steps.tsv"
for t in docker kubectl helm curl python3 sudo git; do command -v $t >/dev/null || { echo "LAB INCOMPLETE: missing $t"; exit 1; }; done

CMDS=$(mktemp -d)
{ python3 blocks.py guide-as-read/live/raycluster-quick-start.md "$CMDS" q
  python3 blocks.py guide-as-read/live/operator-installation.md "$CMDS" o sh,text
  python3 blocks.py guide-as-read/master-da02640/operator-installation.md "$CMDS" m sh,text | grep '^m3'
  python3 blocks.py guide-as-read/job-submission-quickstart.md "$CMDS" j sh,shell,bash | head -1
  python3 blocks.py guide-as-read/kind-quick-start.md "$CMDS" k | head -1; } | tee "$OUT/commands.tsv"
[ "$(grep -c '^q' "$OUT/commands.tsv")" = 16 ] && [ "$(grep -c '^o' "$OUT/commands.tsv")" = 5 ] \
  || { echo "LAB INCOMPLETE: the pages don't have the blocks this lab expects"; exit 1; }

one() { tr '\n' ' ' | tr -s ' ' | cut -c1-700; }
ENVF=$(mktemp)   # [ours] the reader's one shell: exported variables carry from block to block
show() { echo; echo "## $1 ($(date -u +%T))"; sed 's/^/$ /' "$CMDS/$1.sh"; }
run() { show "$1"; (cd "$WORK" && timeout 600 bash -c 'set -a; . "$1"; set +a; . "$2"; rc=$?; export -p > "$1"; exit $rc' _ "$ENVF" "$CMDS/$1.sh") > "$OUT/$1.txt" 2>&1 < /dev/null; RC=$?; cat "$OUT/$1.txt"; echo "[exit $RC]"; }
note() { printf '%s\t%s\t%s\t%s\t%s\n' "$1" "$(grep -v '^#' "$CMDS/$1.sh" 2>/dev/null | grep . | head -1 || echo "$1")" "$2" "$3" "$4" >> "$OUT/steps.tsv"
  echo "-> guide says: $3"; echo "-> happened:   $4"; }
said() { one < "$OUT/$1.txt"; }
sample() { echo "-- the page's sample output ($1):"; sed 's/^/   | /' "$CMDS/$1.sh"; }

echo "guide: https://docs.ray.io/en/latest/kuberay/getting-started/raycluster-quick-start.html"
echo "read: 2027-01-02, the published pages (Ray 2.61.0 docs), code blocks in guide-as-read/live/"
echo "run started $(date -u +%FT%TZ)"
. /etc/os-release
{ kubectl version --client; helm version --short; docker version --format 'docker {{.Server.Version}}'; python3 --version; pip --version
  echo "$PRETTY_NAME"; uname -m; echo "cpus $(nproc)"; free -g | head -2; } 2>&1 | tee "$OUT/versions.txt"
# [ours] have the published pages' code blocks changed since we read them?
for pg in raycluster-quick-start operator-installation; do
  curl -sSL -m 30 "https://docs.ray.io/en/latest/kuberay/getting-started/$pg.html" -o "$OUT/live-$pg.html" \
    && python3 -I pre2md.py "$OUT/live-$pg.html" "https://docs.ray.io/en/latest/kuberay/getting-started/$pg.html" > "$OUT/live-$pg.md" \
    && { diff -q <(grep -v '^<!--' "$OUT/live-$pg.md") <(grep -v '^<!--' guide-as-read/live/$pg.md) >/dev/null && echo "published $pg code blocks: same as our copy" || echo "published $pg code blocks: CHANGED since our 2 Jan read"; } | tee -a "$OUT/versions.txt"
done
WORK=$(mktemp -d)

# ---------- Preparation: install Kind (kind Quick Start, Linux, release binary)
KV=$(curl -sSL -m 30 https://kind.sigs.k8s.io/docs/user/quick-start/ | grep -oE 'kind.sigs.k8s.io/dl/v[0-9]+\.[0-9]+\.[0-9]+/kind-linux-amd64' | head -1 | cut -d/ -f3)
[ -n "$KV" ] || KV=v0.33.0
echo "[ours] {{< stableVersion >}} on the live kind page: $KV"
sed -i "s#{{< stableVersion >}}#$KV#g" "$CMDS/k1.sh"
run k1; note k1 "$RC" 'kind installed in /usr/local/bin' "exit $RC; $(kind version 2>&1 | one)"
kind version 2>&1 | tee -a "$OUT/versions.txt"

# ---------- Step 1: Create a Kubernetes cluster
T0=$(date +%s); run q1; T1=$(date +%s); Q1RC=$RC
note q1 "$RC" 'a local Kubernetes cluster (kindest/node:v1.26.0)' "exit $RC after $((T1-T0)) s; $(grep -iE 'Creating cluster|Ensuring node image|ERROR|failed|Have a nice day|Set kubectl context' "$OUT/q1.txt" | one)"
if ! kubectl get nodes > "$OUT/nodes.txt" 2>&1; then
  cat "$OUT/nodes.txt"
  # [ours] no cluster from the page's node image with this kind. Record why, then go on with kind's own default image
  # so the rest of the page is still tested. The judgement of Step 1 stays as recorded above.
  { echo "## [ours] Step 1 diagnosis"; docker ps -a 2>&1; docker logs kind-control-plane 2>&1 | tail -60
    echo "--- cgroup: $(stat -fc %T /sys/fs/cgroup)"; } > "$OUT/q1-diagnosis.txt" 2>&1; cat "$OUT/q1-diagnosis.txt"
  kind delete cluster
  echo "[ours] fallback: kind create cluster (kind $KV's default node image)"
  kind create cluster 2>&1 | tee "$OUT/q1-fallback.txt"
  kubectl get nodes > "$OUT/nodes.txt" 2>&1 || { cat "$OUT/nodes.txt"; echo "LAB INCOMPLETE: no cluster"; exit 1; }
fi
kubectl get nodes -o wide 2>&1 | tee "$OUT/nodes.txt"

# ---------- Step 2: Deploy a KubeRay operator ("this document": KubeRay Operator Installation)
echo "(operator page Step 1 skipped, as it says: the cluster from the quickstart's Step 1 is there)"
run o2; note o2 "$RC" 'Method 1 (Helm): kuberay repo added, ray-system namespace, kuberay-operator 1.7.0 installed' "exit $RC; $(grep -iE 'has been added|Successfully got|created|STATUS|REVISION|error' "$OUT/o2.txt" | one)"
echo "[ours] waiting for the operator (the quickstart: Once the KubeRay operator is running), at most 300 s"
kubectl -n ray-system wait --for=condition=Available deploy --all --timeout=300s 2>&1 | tee "$OUT/operator-wait.txt"
run o4; note o4 "$RC" 'kuberay-operator-xxxx  1/1  Running' "exit $RC; $(said o4)"
sample o5
{ helm list -A; kubectl -n ray-system get deploy -o jsonpath='{range .items[*]}{.metadata.name}={.spec.template.spec.containers[0].image}{"\n"}{end}'; } 2>&1 | tee -a "$OUT/versions.txt"

# ---------- Step 3: Deploy a RayCluster custom resource
run q2; note q2 "$RC" 'the sample RayCluster CR from the KubeRay Helm chart repo (ray-cluster 1.7.0) is installed' "exit $RC; $(grep -iE 'NAME:|STATUS:|error' "$OUT/q2.txt" | one)"
run q3; note q3 "$RC" 'raycluster-kuberay 1 1 2 3G 0 ready (page sample, at 55s)' "exit $RC, at once: $(said q3)"
sample q4
run q5; note q5 "$RC" 'raycluster-kuberay-head and one ...-worker-workergroup-xxxxx, both 1/1 Running' "exit $RC, at once: $(said q5)"
sample q6
echo "[ours] waiting for both pods (the page: Wait for the pods to reach Running state. This may take a few minutes), at most 900 s"
T0=$(date +%s)
for i in $(seq 1 90); do [ "$(kubectl get pods --selector=ray.io/cluster=raycluster-kuberay --no-headers 2>/dev/null | wc -l)" -ge 2 ] && break; sleep 5; done
kubectl wait --for=condition=Ready pod --selector=ray.io/cluster=raycluster-kuberay --timeout=900s 2>&1 | tee "$OUT/pods-wait.txt"
T1=$(date +%s); echo "[ours] pods Ready after $((T1-T0)) s"
kubectl describe pods --selector=ray.io/cluster=raycluster-kuberay > "$OUT/pods-describe.txt" 2>&1
cp "$CMDS/q3.sh" "$CMDS/q3again.sh"; cp "$CMDS/q5.sh" "$CMDS/q5again.sh"
run q3again; note q3again "$RC" '(ours, same command after the wait) raycluster-kuberay 1 1 2 3G 0 ready' "exit $RC after $((T1-T0)) s wait; $(said q3again)"
run q5again; note q5again "$RC" '(ours, same command after the wait) head and worker 1/1 Running' "exit $RC; $(said q5again)"
kubectl get raycluster raycluster-kuberay -o yaml > "$OUT/raycluster.yaml" 2>&1
kubectl get pods --selector=ray.io/cluster=raycluster-kuberay -o jsonpath='{range .items[*]}{.metadata.name}={.spec.containers[0].image}{"\n"}{end}' 2>&1 | tee -a "$OUT/versions.txt"

# ---------- Step 4, Method 1: Execute a Ray job in the head Pod
run q7; note q7 "$RC" 'raycluster-kuberay-head' "exit $RC; $(said q7)"
run q9; note q9 "$RC" "Connected to Ray cluster ... {'CPU': 2.0, 'memory': 3000000000.0, two node: entries, 'node:__internal_head__': 1.0, object_store_memory}" "exit $RC; $(grep -E 'Connected|CPU|Unable to use a TTY|rror' "$OUT/q9.txt" | one)"
sample q10

# ---------- Step 4, Method 2: ray job submission SDK
run q11; note q11 "$RC" 'raycluster-kuberay-head-svc ClusterIP None <none> 10001/TCP,8265/TCP,6379/TCP,8080/TCP,8000/TCP' "exit $RC; $(said q11)"
sample q12
run q13; note q13 "$RC" '(no output) port 8265 forwarded in the background' "exit $RC; $(said q13)"
sleep 3; echo "[ours] port-forward process: $(pgrep -af 'kubectl port-forward' | one)"
echo "[ours] the ray CLI, as the linked Ray Jobs quickstart says to install it (the quickstart page itself doesn't say)"
run j1; note j1 "$RC" 'pip install "ray[default]" installs Ray with the ray CLI' "exit $RC; ray: $(command -v ray || echo none); $(grep -iE 'externally-managed|Successfully installed ray|No matching distribution|error' "$OUT/j1.txt" | head -3 | one)"
if ! command -v ray >/dev/null; then
  # [ours] the runner's Python wouldn't take it; a virtual environment, the usual way on this Ubuntu
  HEADRAY=$(kubectl exec "$(kubectl get pods --selector=ray.io/node-type=head -o name | head -1)" -- python -c 'import ray,sys; print(ray.__version__, sys.version.split()[0])' 2>/dev/null)
  echo "[ours] fallback: a venv with pip install \"ray[default]\" (head pod has ray/python: $HEADRAY)"
  python3 -m venv /tmp/rayvenv 2>&1 && /tmp/rayvenv/bin/pip install -q "ray[default]" 2>&1 | tail -3
  if [ -x /tmp/rayvenv/bin/ray ]; then export PATH=/tmp/rayvenv/bin:$PATH; echo "export PATH=\"$PATH\"" >> "$ENVF"; fi
  if ! command -v ray >/dev/null; then
    PYV=$(echo "$HEADRAY" | awk '{print $2}' | cut -d. -f1,2); [ -n "$PYV" ] || PYV=3.12
    echo "[ours] fallback 2: uv with Python $PYV (the head pod's)"
    curl -LsSf https://astral.sh/uv/install.sh | sh >/dev/null 2>&1; UV=$HOME/.local/bin/uv
    rm -rf /tmp/rayvenv; $UV venv -q -p "$PYV" /tmp/rayvenv 2>&1 && VIRTUAL_ENV=/tmp/rayvenv $UV pip install -q "ray[default]" 2>&1 | tail -3
    [ -x /tmp/rayvenv/bin/ray ] && { export PATH=/tmp/rayvenv/bin:$PATH; echo "export PATH=\"$PATH\"" >> "$ENVF"; }
  fi
  echo "[ours] ray now: $(command -v ray || echo none) $(ray --version 2>&1 | one)" | tee "$OUT/j1-fallback.txt"
fi
ray --version 2>&1 | tee -a "$OUT/versions.txt"
T0=$(date +%s); run q14; T1=$(date +%s)
note q14 "$RC" "Job 'raysubmit_...' submitted successfully ... {'CPU': 2.0, ...} ... Job 'raysubmit_...' succeeded" "exit $RC after $((T1-T0)) s; $(grep -E 'submitted successfully|succeeded|failed|CPU|rror|Connected' "$OUT/q14.txt" | one)"

# ---------- Step 5: Access the Ray dashboard
echo; echo "## Step 5 [ours: curl instead of a browser] http://127.0.0.1:8265"
DC=$(curl -s -m 20 -o "$OUT/dashboard.html" -w '%{http_code}' http://127.0.0.1:8265/)
curl -s -m 20 http://127.0.0.1:8265/api/jobs/ > "$OUT/dashboard-jobs.json"
JOBS=$(python3 -c 'import json,sys; j=json.load(open(sys.argv[1])); print(len(j), [ (x.get("submission_id"), x.get("status")) for x in j])' "$OUT/dashboard-jobs.json" 2>&1)
note step5 - 'the dashboard at 127.0.0.1:8265 shows the job from Step 4 under Recent jobs' "dashboard HTTP $DC, $(grep -o '<title>[^<]*' "$OUT/dashboard.html" | one); jobs API: $JOBS"
if [ "${SCREENSHOTS:-}" = 1 ] && node -e "require('playwright')" 2>/dev/null; then
  node -e "const {chromium}=require('playwright');(async()=>{const b=await chromium.launch();const p=await b.newPage({viewport:{width:1400,height:900}});await p.goto('http://127.0.0.1:8265/#/overview');await p.waitForTimeout(6000);await p.screenshot({path:process.argv[1]});await b.close()})().catch(e=>{console.log('screenshot failed',e.message)})" "$OUT/dashboard.png"
fi

echo; kubectl version 2>&1 | tee -a "$OUT/versions.txt"
kubectl get pods -A -o wide > "$OUT/pods.txt" 2>&1

# ---------- [ours, not guide steps] Step 4 Method 2 again, with the cause of run 53257252859's stop removed
# There, both attempts stopped at `ray job submit` with ray.exceptions.AuthenticationError: pip gave the ray 2.61.0
# CLI, which turns token authentication on by default (Ray's token-auth page: "Ray 2.61 turns it on by default for
# every cluster"), while the ray-cluster chart (1.8.0 there, from master; 1.7.0 on the published page) runs
# rayproject/ray:2.52.0 with authentication off.
# W1: the same command with RAY_AUTH_MODE=disabled for the client (the opt-out the error message names).
# W2: the same command with a ray CLI of the cluster's own version (2.52.0), in a Python 3.10 venv like the head pod's.
echo; echo "===== [ours] workarounds for Step 4 Method 2"
sed 's/^ray job submit/RAY_AUTH_MODE=disabled ray job submit/' "$CMDS/q14.sh" > "$CMDS/w1.sh"
T0=$(date +%s); run w1; T1=$(date +%s)
note w1 "$RC" "(ours) with RAY_AUTH_MODE=disabled: Job 'raysubmit_...' succeeded" "exit $RC after $((T1-T0)) s; $(grep -E 'submitted successfully|succeeded|failed|CPU|rror' "$OUT/w1.txt" | one)"
CLV=$(kubectl get pods --selector=ray.io/node-type=head -o jsonpath='{.items[0].spec.containers[0].image}' | cut -d: -f2 | cut -d- -f1)
echo "[ours] cluster's ray version from the head image: $CLV"
curl -LsSf https://astral.sh/uv/install.sh | sh > "$OUT/uv-install.txt" 2>&1; UV=$HOME/.local/bin/uv
$UV venv -q -p 3.10 /tmp/ray-match 2>&1 | tail -2; VIRTUAL_ENV=/tmp/ray-match $UV pip install -q "ray[default]==$CLV" 2>&1 | tail -3
echo "[ours] matching CLI: $(/tmp/ray-match/bin/ray --version 2>&1 | one)" | tee -a "$OUT/versions.txt"
{ echo 'export PATH=/tmp/ray-match/bin:$PATH'; cat "$CMDS/q14.sh"; } > "$CMDS/w2.sh"
T0=$(date +%s); run w2; T1=$(date +%s)
note w2 "$RC" "(ours) with a ray $CLV CLI, the page's command unchanged: Job 'raysubmit_...' succeeded" "exit $RC after $((T1-T0)) s; $(grep -E 'submitted successfully|succeeded|failed|CPU|rror' "$OUT/w2.txt" | one)"
curl -s -m 20 http://127.0.0.1:8265/api/jobs/ > "$OUT/dashboard-jobs-after.json"
echo "[ours] jobs API after the workarounds: $(python3 -c 'import json,sys; j=json.load(open(sys.argv[1])); print(len(j), [(x.get("submission_id"), x.get("status")) for x in j])' "$OUT/dashboard-jobs-after.json" 2>&1)"

# ---------- Step 6: Cleanup
run q16; note q16 "$RC" 'port-forward killed; kind cluster deleted' "exit $RC; $(said q16); clusters left: $(kind get clusters 2>&1 | one)"

# ---------- Side route: operator page, Method 2 (Kustomize), on a fresh cluster made by its Step 1
echo; echo "===== side route: KubeRay Operator Installation, Method 2 (Kustomize)"
T0=$(date +%s); run o1; T1=$(date +%s)
note o1 "$RC" 'a local Kubernetes cluster (kindest/node:v1.26.0)' "exit $RC after $((T1-T0)) s; $(grep -iE 'ERROR|failed|Set kubectl context' "$OUT/o1.txt" | one)"
if ! kubectl get nodes >/dev/null 2>&1; then kind delete cluster; echo "[ours] fallback: kind's default node image"; kind create cluster 2>&1 | tail -3; fi
run o3; note o3 "$RC" 'CRDs and the KubeRay operator created in ray-system from github.com/kuberay-project/kuberay ... ?ref=v1.7.0' "exit $RC; $(grep -ciE 'created|configured' "$OUT/o3.txt") objects created; $(grep -iE 'error|unable|fatal|404' "$OUT/o3.txt" | head -3 | one)"
echo "[ours] waiting for the operator, at most 300 s"
kubectl -n ray-system wait --for=condition=Available deploy --all --timeout=300s 2>&1 | tee "$OUT/operator-wait-kustomize.txt"
kubectl get crd -o name 2>&1 | grep ray.io | tee "$OUT/o3-crds.txt"; echo "[ours] ray.io CRDs after the page's Method 2: $(grep -c . "$OUT/o3-crds.txt") (rayclusters needed for Step 3: $(grep -c rayclusters "$OUT/o3-crds.txt"))"
cp "$CMDS/o4.sh" "$CMDS/o4k.sh"; run o4k; note o4k "$RC" 'kuberay-operator-xxxx  1/1  Running' "exit $RC; $(said o4k)"
kubectl -n ray-system get deploy -o jsonpath='{range .items[*]}{.metadata.name}={.spec.template.spec.containers[0].image}{"\n"}{end}' 2>&1 | sed 's/^/kustomize: /' | tee -a "$OUT/versions.txt"
echo "[ours] clean-up of the side route: kind delete cluster"; kind delete cluster 2>&1 | tail -2
# [ours, not guide steps] preview of the unpublished master page (da02640): its Kustomize block (m3) writes a
# kustomization file and runs `kubectl apply -k`. In run 53257846345 that stopped at the rayclusters, rayjobs and
# rayservices CRDs (metadata.annotations over 262144 bytes: client-side apply keeps a copy of each object there).
# m3 as written, then W3 = m3 with --server-side. Each on a fresh cluster from the page's Step 1.
for W in m3 w3; do
  echo; echo "===== [ours] $W"
  cp "$CMDS/o1.sh" "$CMDS/${W}c.sh"; run ${W}c >/dev/null; kubectl get nodes >/dev/null 2>&1 || { kind delete cluster; kind create cluster 2>&1 | tail -1; }
  [ $W = w3 ] && sed 's/^kubectl apply -k /kubectl apply --server-side -k /' "$CMDS/m3.sh" > "$CMDS/$W.sh"
  run $W
  kubectl -n ray-system wait --for=condition=Available deploy --all --timeout=300s 2>&1 | tail -1
  kubectl get crd -o name 2>&1 | grep ray.io | tee "$OUT/$W-crds.txt"
  note $W "$RC" "(ours, master preview) $(grep -E '^kubectl (apply|create)' "$CMDS/$W.sh"): all four ray.io CRDs and the operator" "exit $RC; $(grep -c . "$OUT/$W-crds.txt") ray.io CRDs: $(one < "$OUT/$W-crds.txt"); operator: $(kubectl get pods -n ray-system --no-headers 2>&1 | one)"
  kind delete cluster 2>&1 | tail -1
done

echo "run finished $(date -u +%FT%TZ)"
cat "$OUT/steps.tsv"
