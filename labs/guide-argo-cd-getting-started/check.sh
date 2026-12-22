#!/usr/bin/env bash
# Follows Argo CD's "Getting Started" (stable) word for word on throwaway kind clusters.
# Guide: https://argo-cd.readthedocs.io/en/stable/getting_started/ (source read: guide-as-read/)
# Anything marked [ours] is not in the guide. Needs Docker, kind, kubectl, jq, expect, Homebrew. No cloud account, no secrets.
# Passwords are the throwaway ones these clusters make; they are masked in the log anyway.
set -uo pipefail
cd "$(dirname "$0")"
OUT=${OUT:-evidence/local}; mkdir -p "$OUT"
: > /tmp/mask.sed
exec > >(while IFS= read -r l; do printf '%s\n' "$l" | sed -f /tmp/mask.sed; done | tee "$OUT/run.log") 2>&1
printf 'step\tcommand\texit\tguide_says\twhat_happened\n' > "$OUT/steps.tsv"
mkdir -p bin; KV=$(curl -fsSLI -o /dev/null -w '%{url_effective}' https://github.com/kubernetes-sigs/kind/releases/latest | sed 's|.*/||')
curl -fsSL -o bin/kind "https://github.com/kubernetes-sigs/kind/releases/download/$KV/kind-linux-amd64" && chmod +x bin/kind && export PATH="$PWD/bin:$PATH"
command -v expect >/dev/null || { sudo apt-get update -qq; sudo apt-get install -y -qq expect >/dev/null; }
for t in docker kind kubectl jq expect; do command -v $t >/dev/null || { echo "LAB INCOMPLETE: missing $t"; exit 1; }; done
sudo sysctl -q fs.inotify.max_user_watches=524288 fs.inotify.max_user_instances=512   # [ours] kind's known issue with two clusters

run() { echo; echo "## step $1 ($(date -u +%T))"; echo "\$ $2"; eval "$2"; RC=$?; echo "[exit $RC]"; }
ask() { echo; echo "## step $1 ($(date -u +%T))"; echo "\$ $2"; CMD="$2" expect -f answer.exp; RC=$?; echo "[exit $RC]"; }  # run, with prompts answered
note() { printf '%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4" "$5" >> "$OUT/steps.tsv"; echo "-> guide says: $4"; echo "-> happened:   $5"; }
ready() { echo "[ours] wait for Argo CD; pods when we got here:"; kubectl get pods -n argocd --no-headers 2>&1
  kubectl wait -n argocd deploy --all --for=condition=Available --timeout=600s && kubectl rollout status -n argocd sts/argocd-application-controller --timeout=300s || { echo "LAB INCOMPLETE: Argo CD not ready"; kubectl get pods -n argocd; kubectl get events -n argocd --sort-by=.lastTimestamp | tail -20; exit 1; }; }
cluster() { kind create cluster ${1:-} || { echo "LAB INCOMPLETE: no cluster"; exit 1; }; kubectl wait --for=condition=Ready node --all --timeout=180s; kubectl wait -n kube-system deploy/coredns --for=condition=Available --timeout=180s; }
install_argocd() {
  run "$1.1a" 'kubectl create namespace argocd'
  run "$1.1b" 'kubectl apply -n argocd --server-side --force-conflicts -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml'
  note "$1.1" 'kubectl apply install.yaml' $RC 'a new argocd namespace with all Argo CD services' "exit $RC, image $(kubectl get deploy argocd-server -n argocd -o jsonpath='{.spec.template.spec.containers[0].image}')"; }
guestbook() {  # steps 6 and 7
  run "$1.6a" 'kubectl config set-context --current --namespace=argocd'
  run "$1.6b" 'argocd app create guestbook --repo https://github.com/argoproj/argocd-example-apps.git --path guestbook --dest-server https://kubernetes.default.svc --dest-namespace default'
  note "$1.6" 'argocd app create' $RC 'creates the example guestbook application' "exit $RC"
  sleep 10 # [ours] let Argo CD compare once; asked in the same second, the status lines were still empty (run 1)
  run "$1.7a" 'argocd app get guestbook'
  J=$(argocd app get guestbook -o json 2>/dev/null)
  note "$1.7a" 'argocd app get (before sync)' $RC 'OutOfSync, Missing' "$(jq -r '.status.sync.status+", "+.status.health.status' <<<"$J")"
  run "$1.7b" 'argocd app sync guestbook'; R=$RC
  echo '[ours] wait for the app to be healthy'; argocd app wait guestbook --health --timeout 240 >/dev/null 2>&1; echo "[exit $?]"
  J=$(argocd app get guestbook -o json 2>/dev/null)
  kubectl port-forward -n default svc/guestbook-ui 8099:80 >/dev/null 2>&1 & G=$!; sleep 4
  C=$(curl -s -o "$OUT/guestbook-$1.html" -w '%{http_code}' http://localhost:8099/); kill $G
  note "$1.7b" 'argocd app sync' $R 'the guestbook app is now running' "$(jq -r '.status.sync.status+", "+.status.health.status' <<<"$J"); page HTTP $C, title $(grep -o '<title>.*</title>' "$OUT/guestbook-$1.html")"
  run "$1.7c" 'argocd app resources guestbook'; run "$1.7d" 'argocd app logs guestbook --tail 3'
  note "$1.7c" 'argocd app logs' $RC 'you can view its resource components, logs' "exit $RC"; }

echo "guide: https://argo-cd.readthedocs.io/en/stable/getting_started/"; echo "read: 2026-12-19, argoproj/argo-cd stable (VERSION 3.6.7), file blob $(git hash-object guide-as-read/getting_started.md)"
echo "same as the stable file now? $(curl -fsSL https://raw.githubusercontent.com/argoproj/argo-cd/stable/docs/getting_started.md | cmp -s - guide-as-read/getting_started.md && echo yes || echo NO); stable VERSION now: $(curl -fsSL https://raw.githubusercontent.com/argoproj/argo-cd/stable/VERSION)"
echo "run started $(date -u +%FT%TZ)"
{ kind version; kubectl version --client; docker version --format 'docker {{.Server.Version}}'; uname -m; } 2>&1 | tee "$OUT/versions.txt"

[ -f rerun.env ] && . ./rerun.env
if [ -n "${NOTE_ONLY:-}" ]; then
echo; echo '######## NOTE ONLY: step 1, then step 4 the way its note says, nothing of ours in the login commands, CLI from Homebrew'
cluster; kubectl version | tee -a "$OUT/versions.txt"; install_argocd N
run N.1c 'kubectl config set-context --current --namespace=argocd'
BREW=$(command -v brew || echo /home/linuxbrew/.linuxbrew/bin/brew); run N.2 "$BREW install argocd"; export PATH="$($BREW --prefix)/bin:$PATH"; hash -r
command -v argocd; argocd version --client --short | tee -a "$OUT/versions.txt"; ready
P=$(argocd admin initial-password -n argocd | head -1); echo "s|$P|<initial-password>|g" >> /tmp/mask.sed; export PW="$P" NEWPW="Guide-check-$RANDOM$RANDOM"; echo "s|$NEWPW|<new-password>|g" >> /tmp/mask.sed
SVC=$(kubectl get svc argocd-server -n argocd -o jsonpath='{.spec.clusterIP}')
n=0; for s in "" localhost:8080 argocd-server "$SVC"; do n=$((n+1))
  ask "N.4flag$n" "argocd login${s:+ $s} --port-forward-namespace argocd"; note "N.4flag$n" "argocd login ${s:-(no server)} --port-forward-namespace argocd" $RC 'the CLI reaches the server by port forwarding' "exit $RC"
  export ARGOCD_OPTS='--port-forward-namespace argocd'; ask "N.4env$n" "argocd login${s:+ $s}"; unset ARGOCD_OPTS; note "N.4env$n" "ARGOCD_OPTS set, argocd login ${s:-(no server)}" $RC 'the CLI reaches the server by port forwarding' "exit $RC"
done
echo '[ours] way past it: --port-forward as well, with and without --insecure'
ask N.W1 'argocd login --port-forward --port-forward-namespace argocd'; note N.W1 'argocd login --port-forward --port-forward-namespace argocd' $RC '(not in the guide)' "exit $RC"
ask N.W2 'argocd login --port-forward --port-forward-namespace argocd --insecure'; note N.W2 'the same with --insecure' $RC '(not in the guide)' "exit $RC"
echo "then the note's own setting for the commands after login"
export ARGOCD_OPTS='--port-forward-namespace argocd'
ask N.4c 'argocd account update-password'; note N.4c 'ARGOCD_OPTS as in the note, argocd account update-password' $RC 'changes the password' "exit $RC"
run N.6 'argocd app create guestbook --repo https://github.com/argoproj/argocd-example-apps.git --path guestbook --dest-server https://kubernetes.default.svc --dest-namespace default'; sleep 10
run N.7 'argocd app get guestbook'; note N.7 'app create and get with ARGOCD_OPTS as in the note' $RC 'OutOfSync, Missing' "$(argocd app get guestbook -o json 2>/dev/null | jq -r '.status.sync.status+", "+.status.health.status')"
echo; echo '## summary'; cat "$OUT/steps.tsv"; echo "LAB COMPLETE $(date -u +%FT%TZ)"; kind delete cluster; sleep 2; exit 0
fi

echo; echo '######## ROUTE A: steps 1 to 7, port forwarding'
cluster; kubectl version | tee -a "$OUT/versions.txt"
install_argocd A
run A.1c 'kubectl config set-context --current --namespace=argocd'

echo; echo '## step A.2: both ways the guide names'
BREW=$(command -v brew || echo /home/linuxbrew/.linuxbrew/bin/brew)
run A.2brew "$BREW install argocd"; BP=$($BREW --prefix)/bin
note A.2brew 'brew install argocd' $RC 'the argocd CLI' "$($BP/argocd version --client --short 2>&1 | head -1)"
run A.2curl 'curl -sSL -o argocd-linux-amd64 https://github.com/argoproj/argo-cd/releases/latest/download/argocd-linux-amd64
sudo install -m 555 argocd-linux-amd64 /usr/local/bin/argocd
rm argocd-linux-amd64'
export PATH="/usr/local/bin:$PATH"; hash -r
note A.2curl 'download latest with curl' $RC 'the latest argocd CLI' "$(argocd version --client --short 2>&1 | head -1)"
echo "curl: $(argocd version --client --short | head -1); brew: $($BP/argocd version --client --short | head -1)" | tee -a "$OUT/versions.txt"
ready

run A.3pf 'kubectl port-forward svc/argocd-server -n argocd 8080:443 > /tmp/pf.log 2>&1 &'; PF=$!
sleep 5 # [ours] let the port-forward start
C=$(curl -sk -o /dev/null -w '%{http_code}' https://localhost:8080/); note A.3pf 'kubectl port-forward' 0 'the API server can be accessed using https://localhost:8080' "HTTP $C"

P=$(argocd admin initial-password -n argocd | head -1); [ -n "$P" ] && echo "s|$P|<initial-password>|g" >> /tmp/mask.sed
run A.4a 'argocd admin initial-password -n argocd'; note A.4a 'argocd admin initial-password' $RC 'prints the initial admin password' "$([ -n "$P" ] && echo "a ${#P}-character password" || echo nothing)"
export PW="$P" NEWPW="Guide-check-$RANDOM$RANDOM"; echo "s|$NEWPW|<new-password>|g" >> /tmp/mask.sed
ask A.4b 'argocd login localhost:8080 --insecure'   # "Use the --insecure flag on all Argo CD CLI operations in this guide"
note A.4b 'argocd login localhost:8080 --insecure' $RC 'log in as admin with that password' "exit $RC, user: $(argocd account get-user-info 2>&1 | grep -i username)"
[ $RC = 0 ] || { echo "ROUTE A STOPS at login"; }
ask A.4c 'argocd account update-password'; note A.4c 'argocd account update-password' $RC 'changes the password' "exit $RC"
run A.4d 'kubectl delete secret argocd-initial-admin-secret -n argocd'; PW="$NEWPW"
ask A.4e 'argocd login localhost:8080 --insecure'; note A.4e 'delete the secret, log in with the new password' $RC 'the secret can safely be deleted' "exit $RC"

echo; echo '## [ours] a second kind cluster to register, reachable from the first by its Docker address'
cp ~/.kube/config /tmp/kc.bak
kind create cluster --name external --kubeconfig ext.yaml || echo "[ours] second cluster failed"
IP=$(docker inspect -f '{{.NetworkSettings.Networks.kind.IPAddress}}' external-control-plane)
kubectl --kubeconfig ext.yaml config set-cluster kind-external --server="https://$IP:6443"
KUBECONFIG=~/.kube/config:ext.yaml kubectl config view --flatten > merged.yaml && cp merged.yaml ~/.kube/config
run A.5a 'kubectl config get-contexts -o name'
ask A.5b 'argocd cluster add kind-external'
note A.5b 'argocd cluster add CONTEXTNAME' $RC 'registers the cluster, adds the argocd-manager ServiceAccount' "exit $RC, $(kubectl --context kind-external get sa argocd-manager -n kube-system -o name 2>&1)"
echo '[ours] deploy the same example app to it'
kubectl config set-context --current --namespace=argocd >/dev/null
argocd app create guestbook-ext --repo https://github.com/argoproj/argocd-example-apps.git --path guestbook --dest-server "https://$IP:6443" --dest-namespace default && argocd app sync guestbook-ext >/dev/null 2>&1; argocd app wait guestbook-ext --health --timeout 240 >/dev/null 2>&1; X=$?
note A.5c '[ours] deploy an app to the registered cluster' $X '(not in the guide)' "$(kubectl --context kind-external get deploy guestbook-ui -n default --no-headers 2>&1 | tr -s ' ')"
echo '[ours] for information: the same command with the context of the cluster Argo CD runs in'
ask A.5x 'argocd cluster add kind-kind'

guestbook A
kill $PF 2>/dev/null; sleep 1

echo; echo '## step 4, note: "If it isnt directly accessible ... you can tell the CLI to access it using port forwarding": a flag on every command, or ARGOCD_OPTS'
export ARGOCD_CONFIG_DIR="$PWD/argocd-cfg"  # [ours] a CLI that has not logged in anywhere yet
fresh() { rm -rf "$ARGOCD_CONFIG_DIR"; mkdir -p -m 700 "$ARGOCD_CONFIG_DIR"; }
SVC=$(kubectl get svc argocd-server -n argocd -o jsonpath='{.spec.clusterIP}')
n=0; for s in "" localhost:8080 argocd-server argocd-server.argocd.svc.cluster.local "$SVC"; do n=$((n+1))
  fresh; ask "A.4note$n-flag" "argocd login ${s:+$s }--insecure --port-forward-namespace argocd | head -12; exit \${PIPESTATUS[0]}"
  note "A.4note$n-flag" "argocd login ${s:-(no server)} --port-forward-namespace argocd" $RC 'the CLI reaches the server by port forwarding' "exit $RC"
  fresh; export ARGOCD_OPTS='--port-forward-namespace argocd'; ask "A.4note$n-env" "argocd login ${s:+$s }--insecure | head -12; exit \${PIPESTATUS[0]}"; unset ARGOCD_OPTS
  note "A.4note$n-env" "ARGOCD_OPTS set, argocd login ${s:-(no server)}" $RC 'the CLI reaches the server by port forwarding' "exit $RC"
done
echo '[ours] way past it: add --port-forward as well'
fresh; ask W1 'argocd login --insecure --port-forward --port-forward-namespace argocd'; note W1 'argocd login --port-forward --port-forward-namespace argocd' $RC '(not in the guide)' "exit $RC"
run W1b 'argocd app list --port-forward-namespace argocd --insecure'; note W1b 'argocd app list with only the namespace flag, after that login' $RC 'works through port forwarding' "exit $RC"
run W1c "export ARGOCD_OPTS='--port-forward-namespace argocd'; argocd app list --insecure"; unset ARGOCD_OPTS; note W1c 'argocd app list with ARGOCD_OPTS, after that login' $RC 'works through port forwarding' "exit $RC"
fresh; export ARGOCD_OPTS='--port-forward --port-forward-namespace argocd'; ask W2 'argocd login --insecure'; note W2 'ARGOCD_OPTS with --port-forward added, argocd login' $RC '(not in the guide)' "exit $RC"; unset ARGOCD_OPTS ARGOCD_CONFIG_DIR

echo; echo '## step 3, the LoadBalancer way. kind has no load balancer, so [ours] MetalLB plays the cloud provider'
MLB=$(curl -fsSLI -o /dev/null -w '%{url_effective}' https://github.com/metallb/metallb/releases/latest | sed 's|.*/||'); echo "MetalLB $MLB" | tee -a "$OUT/versions.txt"
kubectl apply -f "https://raw.githubusercontent.com/metallb/metallb/$MLB/config/manifests/metallb-native.yaml" >/dev/null
kubectl wait -n metallb-system deploy/controller --for=condition=Available --timeout=240s; kubectl rollout status -n metallb-system ds/speaker --timeout=240s
NET=$(docker network inspect kind | jq -r '.[0].IPAM.Config[].Subnet' | grep -v : | head -1 | cut -d. -f1-2)
for i in $(seq 1 20); do kubectl apply -f - <<Y && break
apiVersion: metallb.io/v1beta1
kind: IPAddressPool
metadata: {name: pool, namespace: metallb-system}
spec: {addresses: ["$NET.255.200-$NET.255.220"]}
---
apiVersion: metallb.io/v1beta1
kind: L2Advertisement
metadata: {name: l2, namespace: metallb-system}
Y
sleep 3; done
run A.3lb1 "kubectl patch svc argocd-server -n argocd -p '{\"spec\": {\"type\": \"LoadBalancer\"}}'"
sleep 15 # "After a short wait"
run A.3lb2 "kubectl get svc argocd-server -n argocd -o=jsonpath='{.status.loadBalancer.ingress[0].ip}'"
LB=$(kubectl get svc argocd-server -n argocd -o=jsonpath='{.status.loadBalancer.ingress[0].ip}'); note A.3lb 'patch to LoadBalancer, get the IP' $RC 'an external IP address' "${LB:-none}"
if [ -n "$LB" ]; then ask A.4lb "argocd login $LB"; note A.4lb 'argocd login <IP>, answering y to the certificate question' $RC 'log in to the IP' "exit $RC"; fi

kind delete cluster --name external; kind delete cluster; rm -f ~/.kube/config; rm -rf ~/.config/argocd ~/.argocd

echo; echo '######## ROUTE B: step 1, then "Use argocd login --core ... and skip steps 3-5" (CLI from Homebrew)'
cluster
echo '[ours] the note says client-side apply cannot install the CRDs; a server dry run without --server-side:'
kubectl apply --dry-run=server -f https://raw.githubusercontent.com/argoproj/argo-cd/stable/manifests/install.yaml 2>&1 | grep -i 'too long' | head -3
install_argocd B
run B.1c 'kubectl config set-context --current --namespace=argocd'
[ -x "$BP/argocd" ] && export PATH="$BP:$PATH"; hash -r; command -v argocd; ready
run B.1d 'argocd login --core'; note B.1d 'argocd login --core' $RC 'configures CLI access, skip steps 3-5' "exit $RC"
guestbook B

echo; echo '## summary'; cat "$OUT/steps.tsv"
sleep 1; sed -i -f /tmp/mask.sed "$OUT/steps.tsv"
echo "LAB COMPLETE $(date -u +%FT%TZ)"
kind delete cluster; rm -f /tmp/mask.sed.tmp
sleep 2
