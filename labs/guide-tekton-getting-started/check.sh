#!/usr/bin/env bash
# Follows Tekton's two "Getting started" pages word for word, in order, on a throwaway minikube cluster on the runner:
# "Getting started with Tasks" (minikube start, cluster-info, install Tekton Pipelines, watch the pods, the hello Task,
# its TaskRun, get taskrun, logs) and then "Getting Started with Pipelines" (the goodbye Task, the hello-goodbye
# Pipeline, its PipelineRun, tkn pipelinerun logs -f, minikube delete). The Tasks page says to skip its clean-up when
# going on to Pipelines, so its `minikube delete` runs once, at the very end, from the Pipelines page.
# Guides: https://tekton.dev/docs/getting-started/tasks/ and https://tekton.dev/docs/getting-started/pipelines/
#   (live pages read 1 Jan 2027, "Last modified July 22, 2025", commit aa6e0f7 "feat: refresh getting started").
#   Source: tektoncd/website main, content/en/docs/Getting-started/tasks.md blob 5eb4657 and pipelines.md blob c9d3925.
# Prerequisites the pages link to, also run as written: minikube's Get Started page, "Linux / x86-64 / Stable / Binary
#   download" (kubernetes/minikube master, site/content/en/docs/start/_index.md blob b8da75a), and the Tekton CLI page
#   https://tekton.dev/docs/cli/ (tektoncd/cli main, docs/README.md blob 8071c72), Linux tab. Copies in guide-as-read/.
# blocks.py [ours] cuts the code blocks from those copies; each runs as written. Anything marked [ours] is not in the
# guide: reading versions; a 300 s cap per command; stopping the --watch once both pods are 1/1 (the page's Ctrl+C);
# a second look at the TaskRun after it finished (the page shows it finished at once); for tkn, the PPA block the page
# gives for the latest Ubuntu, and only if that leaves no tkn, the .deb block with the Latest release's amd64 .deb
# put in for LINK-TO-THE-PACKAGE (the one named _Linux-64bit.deb); if the PPA block leaves no tkn, a look at why
# (ppa-diagnosis.txt, not a guide step); reading what is on the cluster. No cloud, no secrets.
set -uo pipefail
cd "$(dirname "$0")"; HERE=$PWD
OUT=${OUT:-evidence/local}; mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd)
exec > >(tee "$OUT/run.log") 2>&1
printf 'step\tcommand\texit\tguide_says\twhat_happened\n' > "$OUT/steps.tsv"
for t in docker kubectl curl python3 sudo; do command -v $t >/dev/null || { echo "LAB INCOMPLETE: missing $t"; exit 1; }; done

CMDS=$(mktemp -d)
{ python3 blocks.py guide-as-read/minikube-start.md "$CMDS" m '/Linux/x86-64/Stable/Binary download' | head -1
  python3 blocks.py guide-as-read/tasks.md "$CMDS" t
  python3 blocks.py guide-as-read/pipelines.md "$CMDS" p
  python3 blocks.py guide-as-read/cli-README.md "$CMDS" c '{{% tab "Linux" %}}'; } | tee "$OUT/commands.tsv"
[ "$(grep -c '^t' "$OUT/commands.tsv")" = 11 ] && [ "$(grep -c '^p' "$OUT/commands.tsv")" = 8 ] \
  || { echo "LAB INCOMPLETE: the pages don't have the blocks this lab expects"; exit 1; }

one() { tr '\n' ' ' | tr -s ' ' | cut -c1-600; }
show() { echo; echo "## $1 ($(date -u +%T))"; sed 's/^/$ /' "$CMDS/$1.sh"; }
run() { show "$1"; (cd "$WORK" && timeout 300 bash "$CMDS/$1.sh") > "$OUT/$1.txt" 2>&1; RC=$?; cat "$OUT/$1.txt"; echo "[exit $RC]"; }
note() { printf '%s\t%s\t%s\t%s\t%s\n' "$1" "$(grep -v '^#' "$CMDS/$1.sh" 2>/dev/null | grep . | head -1 || echo "$1")" "$2" "$3" "$4" >> "$OUT/steps.tsv"
  echo "-> guide says: $3"; echo "-> happened:   $4"; }
said() { one < "$OUT/$1.txt"; }
save() { cp "$CMDS/$1.yaml" "$WORK/$2"; echo; echo "## $1: saved as $2 (the page: create a file named $2)"; cat "$WORK/$2"; }

echo "guides: https://tekton.dev/docs/getting-started/tasks/ then https://tekton.dev/docs/getting-started/pipelines/"
echo "read: 2027-01-01, tektoncd/website main tasks.md blob 5eb4657, pipelines.md blob c9d3925 (Last modified July 22, 2025)"
echo "run started $(date -u +%FT%TZ)"
. /etc/os-release
{ kubectl version --client; docker version --format 'docker {{.Server.Version}}'; echo "$PRETTY_NAME"; uname -m; echo "cpus $(nproc)"; free -g | head -2; } 2>&1 | tee "$OUT/versions.txt"
WORK=$(mktemp -d)

# ---------- Prerequisite: install minikube (its Get Started page, Linux x86-64 stable binary)
run m1; note m1 "$RC" 'minikube installed in /usr/local/bin' "exit $RC; $(minikube version 2>&1 | one)"
command -v minikube >/dev/null || { echo "LAB INCOMPLETE: no minikube"; exit 1; }
minikube version 2>&1 | tee -a "$OUT/versions.txt"

# ---------- Getting started with Tasks: Create a Kubernetes cluster
T0=$(date +%s); run t1; T1=$(date +%s)
note t1 "$RC" 'takes a few seconds; ends with: Done! kubectl is now configured to use "minikube" cluster and "default" namespace by default' \
  "exit $RC after $((T1-T0)) s; $(grep -E 'driver|Preparing Kubernetes|Done!' "$OUT/t1.txt" | one)"
kubectl get nodes -o wide > "$OUT/nodes.txt" 2>&1 || { cat "$OUT/nodes.txt"; echo "LAB INCOMPLETE: no cluster"; minikube delete; exit 1; }
cat "$OUT/nodes.txt"
run t2; note t2 "$RC" 'Kubernetes control plane is running at ... / CoreDNS is running at ...' "exit $RC; $(grep -E 'is running at' "$OUT/t2.txt" | sed 's/\x1b\[[0-9;]*m//g' | one)"

# ---------- Install Tekton Pipelines
run t3; note t3 "$RC" 'installs the latest version of Tekton Pipelines' "exit $RC; $(grep -c . "$OUT/t3.txt") lines; $(grep -iE 'error|unable|warning' "$OUT/t3.txt" | head -3 | one)"
show t4; echo "[ours] the watch runs until both pods show 1/1, then we stop it (the page: Hit Ctrl + C), at most 300 s"
(cd "$WORK" && exec bash "$CMDS/t4.sh") > "$OUT/t4.txt" 2>&1 & W=$!
T0=$(date +%s); READY=no
while [ $(( $(date +%s) - T0 )) -lt 300 ]; do
  if grep -qE '^tekton-pipelines-controller-\S+\s+1/1' "$OUT/t4.txt" && grep -qE '^tekton-pipelines-webhook-\S+\s+1/1' "$OUT/t4.txt"; then READY=yes; break; fi
  sleep 2; done
T1=$(date +%s); kill $W 2>/dev/null; pkill -f 'kubectl get pods --namespace tekton-pipelines --watch' 2>/dev/null; wait $W 2>/dev/null
cat "$OUT/t4.txt"
note t4 - 'tekton-pipelines-controller and tekton-pipelines-webhook show 1/1 under READY' \
  "both 1/1: $READY after $((T1-T0)) s; pods seen: $(awk 'NR>1{print $1}' "$OUT/t4.txt" | sed -E 's/-[a-z0-9]+-[a-z0-9]+$//' | sort -u | one)"
{ echo "pipelines-info version: $(kubectl -n tekton-pipelines get cm pipelines-info -o jsonpath='{.data.version}' 2>&1)"
  kubectl -n tekton-pipelines get deploy -o jsonpath='{range .items[*]}{.metadata.name}={.spec.template.spec.containers[0].image}{"\n"}{end}' 2>&1; } | tee -a "$OUT/versions.txt"
kubectl get crd -o name 2>&1 | grep tekton.dev | tee "$OUT/crds.txt"

# ---------- Create and run a basic Task
save t5 hello-world.yaml
run t6; note t6 "$RC" 'task.tekton.dev/hello created' "exit $RC; $(said t6)"
save t7 hello-world-run.yaml
run t8; note t8 "$RC" '(the page shows no output) launches the Task' "exit $RC; $(said t8)"
run t9; note t9 "$RC" 'hello-task-run  True  Succeeded (SUCCEEDED True confirms the TaskRun completed with no errors)' "exit $RC, at once: $(said t9)"
if ! grep -qE 'hello-task-run\s+True\s+Succeeded' "$OUT/t9.txt"; then
  echo "[ours] not finished yet; waiting for it, then the same command again"
  kubectl wait --for=condition=Succeeded taskrun/hello-task-run --timeout=240s 2>&1 | tee "$OUT/t9-wait.txt"
  cp "$CMDS/t9.sh" "$CMDS/t9again.sh"; run t9again
  note t9again "$RC" '(ours, same command after it finished) hello-task-run True Succeeded' "exit $RC; $(said t9again)"
fi
run t10; note t10 "$RC" 'Hello World' "exit $RC; $(said t10)"
kubectl get taskrun hello-task-run -o yaml > "$OUT/taskrun.yaml" 2>&1
echo "(Tasks page clean-up skipped, as it says when going on to the Pipelines tutorial)"

# ---------- Getting Started with Pipelines: prerequisite, install tkn (the CLI page, Linux tab)
echo; echo "[ours] the runner is $PRETTY_NAME: the page's PPA block for the latest Ubuntu releases first"
run c2; CRC=$RC
note c2 "$CRC" 'tkn installed from the TektonCD CLI PPA' "exit $CRC; tkn: $(command -v tkn || echo none); $(grep -iE 'err|not have a Release|404|Unable to locate|Setting up' "$OUT/c2.txt" | head -4 | one)"
if ! command -v tkn >/dev/null; then
  # [ours] why the PPA block stopped: is it the runner (no /root/.gnupg) or the block itself? Read-only looks first,
  # then the block's gpg and last lines once more after creating /root/.gnupg. Nothing here counts as a guide step.
  { echo "## [ours] PPA diagnosis"
    echo "--- /root/.gnupg before: $(sudo ls -ld /root/.gnupg 2>&1)"
    echo "--- sudo HOME: $(sudo sh -c 'echo $HOME') ; sudo: $(sudo --version 2>&1 | head -1)"
    echo "--- keyring file: $(sudo file /etc/apt/keyrings/tektoncd.gpg 2>&1) ; $(sudo stat -c '%a %U:%G %s bytes' /etc/apt/keyrings/tektoncd.gpg 2>&1)"
    echo "--- series the PPA serves:"; curl -s -m 20 http://ppa.launchpad.net/tektoncd/cli/ubuntu/dists/ | grep -o 'href="[a-z]*/"' | tr '\n' ' '; echo
    echo "--- the gpg line again, after sudo mkdir -m 700 -p /root/.gnupg:"
    sudo mkdir -m 700 -p /root/.gnupg
    grep '^sudo gpg' "$CMDS/c2.sh" > "$CMDS/c2gpg.sh"; cat "$CMDS/c2gpg.sh"; bash "$CMDS/c2gpg.sh" 2>&1; echo "[exit $?]"
    echo "--- keyring file now: $(sudo file /etc/apt/keyrings/tektoncd.gpg 2>&1) ; $(sudo stat -c '%a %U:%G %s bytes' /etc/apt/keyrings/tektoncd.gpg 2>&1)"
    echo "--- the block's last line again:"; tail -1 "$CMDS/c2.sh"; timeout 300 bash -c "$(tail -1 "$CMDS/c2.sh")" 2>&1 | grep -vE '^(Get|Hit):|^$|stable CLI'; echo "[exit ${PIPESTATUS[0]}]"
    echo "--- tkn now: $(command -v tkn || echo none) $(tkn version 2>&1 | head -1)"
  } > "$OUT/ppa-diagnosis.txt" 2>&1; cat "$OUT/ppa-diagnosis.txt"
fi
if ! command -v tkn >/dev/null; then
  echo "[ours] no tkn from the PPA; the .deb block, with the Latest release's amd64 .deb for LINK-TO-THE-PACKAGE"
  sudo rm -f /etc/apt/sources.list.d/tektoncd-ubuntu-cli.list /etc/apt/keyrings/tektoncd.gpg   # [ours] so the PPA line doesn't stay on the runner
  AUTH=(); [ -n "${GITHUB_TOKEN:-}" ] && AUTH=(-H "Authorization: Bearer $GITHUB_TOKEN")
  curl -sSf "${AUTH[@]}" https://api.github.com/repos/tektoncd/cli/releases/latest > "$OUT/tkn-release-latest.json" || echo "release lookup failed"
  DEB=$(python3 -c 'import json,sys; r=json.load(open(sys.argv[1])); print(r["tag_name"], r["published_at"], file=sys.stderr); print(next(a["browser_download_url"] for a in r["assets"] if a["name"].endswith("_Linux-64bit.deb")))' "$OUT/tkn-release-latest.json" 2>>"$OUT/versions.txt")
  echo "[ours] LINK-TO-THE-PACKAGE = $DEB; PACKAGE-NAME = $(basename "$DEB")"
  sed -e "s#LINK-TO-THE-PACKAGE#$DEB#" -e "s#PACKAGE-NAME#$(basename "$DEB")#" "$CMDS/c1.sh" > "$CMDS/c1f.sh"
  run c1f; note c1f "$RC" 'tkn installed from the .deb on the Releases page' "exit $RC; tkn: $(command -v tkn || echo none); $(tail -2 "$OUT/c1f.txt" | one)"
fi
command -v tkn >/dev/null || { echo "LAB INCOMPLETE: no tkn"; minikube delete; exit 1; }
tkn version 2>&1 | tee -a "$OUT/versions.txt"

# ---------- Create and run a second Task
save p1 goodbye-world.yaml
run p2; note p2 "$RC" '(no output shown) the goodbye Task is applied' "exit $RC; $(said p2)"
# ---------- Create and run a Pipeline
save p3 hello-goodbye-pipeline.yaml
run p4; note p4 "$RC" '(no output shown) the Pipeline is applied' "exit $RC; $(said p4)"
save p5 hello-goodbye-pipeline-run.yaml
run p6; note p6 "$RC" 'pipelinerun.tekton.dev/hello-goodbye-run created' "exit $RC; $(said p6)"
T0=$(date +%s); run p7; T1=$(date +%s)
note p7 "$RC" 'both Tasks completed: [hello : echo] Hello World!  then  [goodbye : goodbye] Goodbye Tekton!' "exit $RC after $((T1-T0)) s; $(said p7)"
kubectl get pipelinerun hello-goodbye-run 2>&1 | tee "$OUT/pipelinerun.txt"
kubectl get taskrun 2>&1 | tee "$OUT/taskruns.txt"
kubectl get pipelinerun hello-goodbye-run -o yaml > "$OUT/pipelinerun.yaml" 2>&1
tkn pipelinerun describe hello-goodbye-run > "$OUT/pipelinerun-describe.txt" 2>&1

echo; kubectl version 2>&1 | tee -a "$OUT/versions.txt"
kubectl get pods -A -o wide > "$OUT/pods.txt" 2>&1

# ---------- Cleanup (Pipelines page; the same command as the Tasks page's)
run p8; note p8 "$RC" 'Deleting "minikube" ... Removed all traces of the "minikube" cluster.' "exit $RC; $(said p8)"
# [ours, not a guide step] the PPA block in clean Ubuntu 24.04 and 26.04 containers (ppa-check.sh)
echo; echo "## [ours] PPA block in clean containers"; bash "$HERE/ppa-check.sh" "$CMDS/c2.sh"
echo "run finished $(date -u +%FT%TZ)"
cat "$OUT/steps.tsv"
