#!/usr/bin/env bash
# Follows Helm's Quickstart Guide word for word on a throwaway kind cluster.
#   Part A: the current page (Helm 4), https://helm.sh/docs/intro/quickstart   (source: helm/helm-www docs/intro/quickstart.md)
#   Part B: the Helm 3 page,            https://helm.sh/docs/v3/intro/quickstart (source: versioned_docs/version-3/intro/quickstart.md)
# Copies of both files as read on 22 Dec 2026 are in guide-as-read/. Anything marked [ours] is not in the guide.
# Needs Docker, kubectl, curl, jq. No cloud account, no sign-up, no secrets.
set -uo pipefail
cd "$(dirname "$0")"
OUT=${OUT:-evidence/local}; mkdir -p "$OUT"
exec > >(tee "$OUT/run.log") 2>&1
printf 'step\tcommand\texit\tguide_says\twhat_happened\n' > "$OUT/steps.tsv"
WWW=https://raw.githubusercontent.com/helm/helm-www/main

run()  { echo; echo "## step $1 ($(date -u +%T))"; echo "\$ $2"; eval "$2"; RC=$?; echo "[exit $RC]"; }
note() { printf '%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4" "$5" >> "$OUT/steps.tsv"; echo "-> guide says: $4"; echo "-> happened:   $5"; }
pfkill() { pkill -f 'kubectl port-forward' 2>/dev/null; sleep 1; }

echo "run started $(date -u +%FT%TZ)"
echo "guide A: https://helm.sh/docs/intro/quickstart, read 2026-12-22, helm-www main e444c4e, file blob $(git hash-object guide-as-read/quickstart-helm4.md)"
echo "guide B: https://helm.sh/docs/v3/intro/quickstart, read 2026-12-22, helm-www main e444c4e, file blob $(git hash-object guide-as-read/quickstart-helm3.md)"
echo "A same as main now? $(curl -fsSL $WWW/docs/intro/quickstart.md | cmp -s - guide-as-read/quickstart-helm4.md && echo yes || echo NO)"
echo "B same as main now? $(curl -fsSL $WWW/versioned_docs/version-3/intro/quickstart.md | cmp -s - guide-as-read/quickstart-helm3.md && echo yes || echo NO)"

# Prerequisite 1: a Kubernetes cluster. The page recommends the latest stable release, "in most cases the second-latest minor".
# [ours] newest kind, with its default node image.
mkdir -p bin bin3; KV=$(curl -fsSLI -o /dev/null -w '%{url_effective}' https://github.com/kubernetes-sigs/kind/releases/latest | sed 's|.*/||')
curl -fsSL -o bin/kind "https://github.com/kubernetes-sigs/kind/releases/download/$KV/kind-linux-amd64" && chmod +x bin/kind
export PATH="$PWD/bin:$PATH"
for t in docker kind kubectl curl jq; do command -v $t >/dev/null || { echo "LAB INCOMPLETE: missing $t"; exit 1; }; done
kind create cluster || { echo "LAB INCOMPLETE: no cluster"; exit 1; }
kubectl wait --for=condition=Ready node --all --timeout=180s
{ kind version; kubectl version; docker version --format 'docker {{.Server.Version}}'; uname -m; } 2>&1 | tee "$OUT/versions.txt"

echo; echo '######## PART A: the current Quickstart (Helm 4)'
echo; echo '## Install Helm: the install page "From Script" (official), and Homebrew for comparison'
run A.0 'curl -fsSL -o get_helm.sh https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-4
chmod 700 get_helm.sh
./get_helm.sh'
hash -r; H4=$(command -v helm)
note A.0 'get-helm-4 script' $RC 'the latest Helm' "exit $RC, $($H4 version --short 2>&1)"
BREW=$(command -v brew || echo /home/linuxbrew/.linuxbrew/bin/brew)
if [ -x "$BREW" ]; then run A.0b "$BREW install helm"; note A.0b 'brew install helm' $RC 'Helm from Homebrew (community)' "exit $RC, $($($BREW --prefix)/bin/helm version --short 2>&1)"; fi
echo "helm (script): $($H4 version 2>&1)" | tee -a "$OUT/versions.txt"

run A.1 'helm search hub podinfo'
note A.1 'helm search hub podinfo' $RC 'a podinfo row, chart 6.11.2, app 6.11.2' "$(helm search hub podinfo 2>&1 | grep -m1 'podinfo/po' | tr -s ' \t' ' ')"

run A.2 'helm install my-podinfo oci://ghcr.io/stefanprodan/charts/podinfo --version 6.11.2'
note A.2 'helm install my-podinfo oci://.../podinfo --version 6.11.2' $RC 'Pulled: ghcr.io/stefanprodan/charts/podinfo:6.11.2, STATUS: deployed' "exit $RC, status $(helm status my-podinfo -o json 2>/dev/null | jq -r .info.status)"

echo '[ours] pods at the moment a reader runs the next command:'; kubectl get pods -o wide 2>&1
helm get manifest my-podinfo | grep -E '^(kind|  name):' | paste - - | awk '{print $2"/"$4}' > /tmp/objs.txt; echo "[ours] objects in the release: $(tr '\n' ' ' < /tmp/objs.txt)"
run A.3a 'kubectl port-forward svc/my-podinfo 9898:9898 &'
sleep 3   # [ours] the time a person takes to type the next line
run A.3b 'curl http://localhost:9898'
B=$(curl -s --max-time 5 http://localhost:9898); echo "$B" > "$OUT/podinfo-first.json"
note A.3 'port-forward, then curl at once' $RC 'JSON with hostname, version 6.7.1, "greetings from podinfo v6.7.1"' "exit $RC, version $(jq -r .version <<<"$B" 2>/dev/null || echo none), message $(jq -r .message <<<"$B" 2>/dev/null || echo none)"
pfkill
echo '[ours] the same two commands again once the pod is ready'
kubectl rollout status deploy/my-podinfo --timeout=180s
run A.3c 'kubectl port-forward svc/my-podinfo 9898:9898 &'
sleep 3
run A.3d 'curl http://localhost:9898'
B=$(curl -s --max-time 5 http://localhost:9898); echo "$B" > "$OUT/podinfo-ready.json"
note A.3r '[ours] the same once the pod is ready' $RC 'JSON with hostname, version 6.7.1, "greetings from podinfo v6.7.1"' "exit $RC, hostname $(jq -r .hostname <<<"$B" 2>/dev/null), version $(jq -r .version <<<"$B" 2>/dev/null), message $(jq -r .message <<<"$B" 2>/dev/null), goos $(jq -r .goos <<<"$B" 2>/dev/null), goarch $(jq -r .goarch <<<"$B" 2>/dev/null)"
pfkill

run A.4 'helm show chart oci://ghcr.io/stefanprodan/charts/podinfo --version 6.11.2'
note A.4 'helm show chart oci://...' $RC 'shows what the chart contains' "exit $RC, $(helm show chart oci://ghcr.io/stefanprodan/charts/podinfo --version 6.11.2 2>/dev/null | grep -E '^(version|appVersion):' | tr '\n' ' ')"

run A.5 'helm list'
note A.5 'helm list' $RC 'my-podinfo, REVISION 1, deployed, podinfo-6.11.2, APP VERSION 6.7.1' "$(helm list -o json | jq -r '.[]|"\(.name), rev \(.revision), \(.status), \(.chart), app \(.app_version)"')"
run A.5b 'helm ls'; note A.5b 'helm ls' $RC 'same list' "exit $RC, $(helm ls -q | tr '\n' ' ')"

run A.6 'helm uninstall my-podinfo'
sleep 5  # [ours] give deletion a moment
LEFT=$(while read -r o; do kubectl get "$o" --no-headers 2>/dev/null; done < /tmp/objs.txt | wc -l); kubectl get pods 2>&1
HS=$(helm status my-podinfo 2>&1 | head -1); HSEC=$(kubectl get secret -l owner=helm,name=my-podinfo --no-headers 2>/dev/null | wc -l)
note A.6 'helm uninstall my-podinfo' $RC 'release "my-podinfo" uninstalled; all resources and the release history removed' "exit $RC, $LEFT labelled objects left, $HSEC release Secrets left, helm status: $HS"

echo; echo '## the --keep-history paragraph: install again, uninstall with the flag, status, then rollback ("undelete")'
helm install my-podinfo oci://ghcr.io/stefanprodan/charts/podinfo --version 6.11.2 >/dev/null 2>&1; kubectl rollout status deploy/my-podinfo --timeout=180s >/dev/null 2>&1   # [ours] same install as step A.2
run A.7a 'helm uninstall my-podinfo --keep-history'
note A.7a 'helm uninstall my-podinfo --keep-history' $RC 'release history kept' "exit $RC"
run A.7b 'helm status my-podinfo'
note A.7b 'helm status my-podinfo' $RC 'Status: UNINSTALLED' "exit $RC, $(helm status my-podinfo 2>&1 | grep -i '^status')"
run A.7c 'helm rollback my-podinfo'
kubectl rollout status deploy/my-podinfo --timeout=180s
kubectl port-forward svc/my-podinfo 9898:9898 >/dev/null 2>&1 & sleep 3
B=$(curl -s --max-time 5 http://localhost:9898); pfkill
note A.7c 'helm rollback my-podinfo' $RC 'you can even undelete a release (with helm rollback)' "exit $RC, status $(helm status my-podinfo -o json 2>/dev/null | jq -r '.info.status+", revision "+(.version|tostring)'), curl version $(jq -r .version <<<"$B" 2>/dev/null || echo none)"
run A.7d 'helm history my-podinfo'
helm uninstall my-podinfo >/dev/null 2>&1   # [ours] clean up before part B

run A.8a 'helm help > /tmp/h.txt; R=$?; head -5 /tmp/h.txt; (exit $R)'; note A.8a 'helm help' $RC 'the help text' "exit $RC"
run A.8b 'helm get -h > /tmp/h.txt; R=$?; head -5 /tmp/h.txt; (exit $R)'; note A.8b 'helm get -h' $RC 'help for helm get' "exit $RC"

echo; echo '######## PART B: the Helm 3 Quickstart (helm.sh/docs/v3/intro/quickstart), with the latest Helm 3'
echo '## Install Helm 3: the v3 install page "From Script"; [ours] into its own folder so it does not replace Helm 4'
curl -fsSL -o get_helm3.sh https://raw.githubusercontent.com/helm/helm/main/scripts/get-helm-3 && chmod 700 get_helm3.sh
HELM_INSTALL_DIR="$PWD/bin3" USE_SUDO=false ./get_helm3.sh; RC=$?
H3="$PWD/bin3/helm"
note B.0 'get-helm-3 script' $RC 'the latest Helm 3' "exit $RC, $($H3 version --short 2>&1)"
echo "helm 3: $($H3 version 2>&1)" | tee -a "$OUT/versions.txt"
export PATH="$PWD/bin3:$PATH"; hash -r; echo "[ours] Helm 3 first on PATH from here: $(command -v helm), $(helm version --short)"

run B.1 'helm repo add bitnami https://charts.bitnami.com/bitnami'
note B.1 'helm repo add bitnami https://charts.bitnami.com/bitnami' $RC 'repository added' "exit $RC"
run B.2 'helm search repo bitnami > /tmp/s.txt; R=$?; head -8 /tmp/s.txt; (exit $R)'
note B.2 'helm search repo bitnami' $RC 'a list of bitnami charts' "$(helm search repo bitnami 2>/dev/null | tail -n +2 | wc -l) charts; mysql row: $(helm search repo bitnami/mysql 2>/dev/null | grep -m1 'bitnami/mysql ' | tr -s ' \t' ' ')"
run B.3a 'helm repo update              # Make sure we get the latest list of charts'
run B.3b 'helm install bitnami/mysql --generate-name'
REL=$(helm list -q | grep -m1 '^mysql-'); echo "release: $REL"
note B.3 'helm install bitnami/mysql --generate-name' $RC 'NAME: mysql-<number>, STATUS: deployed' "exit $RC, release $REL, status $(helm status "$REL" -o json 2>/dev/null | jq -r .info.status)"
helm get notes "$REL" > "$OUT/mysql-notes.txt" 2>&1; grep -n -i -E 'warn|bitnami|legacy|subscription|secure' "$OUT/mysql-notes.txt" | head -20
echo '[ours] wait up to 6 minutes for the MySQL pod to be ready'
kubectl wait pod -l app.kubernetes.io/instance="$REL" --for=condition=Ready --timeout=360s; W=$?
kubectl get pods -l app.kubernetes.io/instance="$REL" -o wide 2>&1
IMG=$(kubectl get pods -l app.kubernetes.io/instance="$REL" -o jsonpath='{range .items[*]}{range .spec.containers[*]}{.image} {end}{end}')
ST=$(kubectl get pods -l app.kubernetes.io/instance="$REL" -o jsonpath='{range .items[*]}{range .status.containerStatuses[*]}{.state}{end}{end}' | cut -c1-300)
kubectl get events --sort-by=.lastTimestamp 2>&1 | tail -15 | cut -c1-250
note B.3w '[ours] is MySQL running?' $W '(the page shows only that the release is deployed)' "ready exit $W; image $IMG; state $ST"
run B.4a 'helm show chart bitnami/mysql'; note B.4a 'helm show chart bitnami/mysql' $RC 'chart information' "exit $RC, $(helm show chart bitnami/mysql 2>/dev/null | grep -E '^(version|appVersion):' | tr '\n' ' ')"
run B.4b 'helm show all bitnami/mysql > /tmp/showall.txt; wc -l /tmp/showall.txt'; note B.4b 'helm show all bitnami/mysql' $RC 'all information about the chart' "exit $RC"
run B.5 'helm list'
note B.5 'helm list' $RC 'mysql-<number>, deployed, a mysql chart and app version' "$(helm list -o json | jq -r '.[]|"\(.name), rev \(.revision), \(.status), \(.chart), app \(.app_version)"')"
run B.6 "helm uninstall $REL"; sleep 5
note B.6 'helm uninstall mysql-<number>' $RC 'release uninstalled, resources and history removed' "exit $RC, $(kubectl get all -l app.kubernetes.io/instance="$REL" --no-headers 2>/dev/null | wc -l) objects left, PVCs left: $(kubectl get pvc -l app.kubernetes.io/instance="$REL" --no-headers 2>/dev/null | wc -l), status: $(helm status "$REL" 2>&1 | head -1)"
run B.8 'helm get -h > /tmp/h.txt; R=$?; head -3 /tmp/h.txt; (exit $R)'; note B.8 'helm get -h' $RC 'help for helm get' "exit $RC"

echo; echo '## summary'; cat "$OUT/steps.tsv"; cat "$OUT/versions.txt"
echo "LAB COMPLETE $(date -u +%FT%TZ)"
kind delete cluster; exit 0
