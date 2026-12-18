#!/usr/bin/env bash
# Kubernetes CVE-2026-126533 and CVE-2026-124275: which Kubernetes does a NEW cluster get today from kind, minikube,
# k3d, k3s, RKE2, k0s and MicroK8s, installed the way each project's quick start says? Fixed: 1.37.4, 1.36.8, 1.35.12.
# Reads versions and settings only. Nothing here triggers either bug. Runs on a throwaway Ubuntu VM. $0.
set -uo pipefail
cd "$(dirname "$0")"
OUT=${OUT:-evidence/local}; mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd)
exec > >(tee "$OUT/run.log") 2>&1
S=$OUT/source.tsv; N=$OUT/new-clusters.tsv; C=$OUT/channels.tsv; U=$OUT/updates.tsv; P=$OUT/policy.tsv; D=$OUT/build-dates.tsv; W=$(mktemp -d)
date -u +"start %FT%TZ"; nproc; free -g | sed -n 2p
row() { local f=$1; shift; (IFS=$'\t'; echo "$*") | tee -a "$f"; }
get() { curl -fsSL --retry 4 --retry-delay 3 -m 60 "$@"; }
gh_() { get -H "Authorization: Bearer ${GH_TOKEN:-}" -H 'Accept: application/vnd.github+json' "https://api.github.com/$1"; }
verdict() { local v=${1#v} a b c; v=${v%%[-+]*}; IFS=. read -r a b c <<<"$v"; [ -n "${c:-}" ] || { echo "?"; return; }
  case "$b" in 38) echo "1.38, see source table";; 37) [ "$c" -ge 4 ] && echo fixed || echo AFFECTED;; 36) [ "$c" -ge 8 ] && echo fixed || echo AFFECTED;;
  35) [ "$c" -ge 12 ] && echo fixed || echo AFFECTED;; *) [ "$b" -lt 35 ] && echo "AFFECTED, branch gets no fix" || echo "?";; esac; }
api() { kubectl "$@" get --raw /version 2>/dev/null | jq -r .gitVersion; }
up() { local i; for i in $(seq 1 90); do [ -n "$(api "$@")" ] && return 0; sleep 3; done; return 1; }
kcm() { kubectl "$@" -n kube-system get pods -o json 2>/dev/null | jq -r '[.items[]|select(.metadata.name|test("^kube-controller-manager"))][0] | (.spec.containers[0].image|sub(".*:";"")) + " / " + ([.spec.containers[0].command[]?,.spec.containers[0].args[]?]|map(select(test("use-service-account-credentials")))|join(" "))'; }

echo "== 1. Is the fix in the 1.38.0 source? The Kubernetes mail and issues name 1.37.4, 1.36.8 and 1.35.12 only."
row "$S" "pull request" "file" "v1.37.3" "v1.37.4" "v1.36.8" "v1.35.12" "v1.38.0" "merge commit is in v1.38.0"
for n in 144791 144792; do
  sha=$(gh_ repos/kubernetes/kubernetes/pulls/$n | jq -r .merge_commit_sha)
  anc=$(gh_ "repos/kubernetes/kubernetes/compare/$sha...v1.38.0?per_page=1" | jq -r '.status + ", behind_by " + (.behind_by|tostring)')
  gh_ "repos/kubernetes/kubernetes/pulls/$n/files?per_page=100" >"$W/pr.json"
  jq -r '.[]|select(.filename|test("_test.go$")|not)|select(.filename|endswith(".go"))|.filename' "$W/pr.json" >"$W/files"
  while read -r f; do
    jq -r --arg f "$f" '.[]|select(.filename==$f)|.patch' "$W/pr.json" | grep '^+' | sed 's/^+//' | awk '{$1=$1};length>8' >"$W/add"
    r=(); for t in v1.37.3 v1.37.4 v1.36.8 v1.35.12 v1.38.0; do get "https://raw.githubusercontent.com/kubernetes/kubernetes/$t/$f" 2>/dev/null | awk '{$1=$1};1' >"$W/have"
      k=0; T=0; while read -r l; do T=$((T+1)); grep -qxF -- "$l" "$W/have" && k=$((k+1)); done <"$W/add"; r+=("$k of $T added lines"); done
    row "$S" "#$n" "$f" "${r[@]}" "$anc"
  done <"$W/files"
done
echo "stable.txt: $(get https://dl.k8s.io/release/stable.txt)"

echo "== 2. What the release channels point to"
row "$C" source name version verdict
for p in k3s rke2; do get https://update.$p.io/v1-release/channels | jq -r '.data[]|select(.name|test("^(stable|latest|v1\\.3[4-9])$"))|[.name,.latest]|@tsv' | while IFS=$'\t' read -r n v; do row "$C" "$p channel" "$n" "$v" "$(verdict "$v")"; done; done
v=$(get https://docs.k0sproject.io/stable.txt); row "$C" "k0s stable.txt" stable "$v" "$(verdict "$v")"
for t in v1.38.0 v1.37.4 v1.37.3 v1.36.8 v1.35.12; do c=$(curl -s -o /dev/null -m 30 -w '%{http_code}' https://hub.docker.com/v2/repositories/kindest/node/tags/$t); row "$C" "kindest/node on Docker Hub" "$t" "HTTP $c" "$([ "$c" = 200 ] && echo "image exists" || echo "no image")"; done
for m in 1.38 1.37 1.36 1.35; do v=$(get https://dl.k8s.io/release/stable-$m.txt); row "$C" "dl.k8s.io (kubeadm)" "stable-$m" "$v" "$(verdict "$v")"; done
snap info microk8s >"$W/snap" 2>/dev/null; grep -E '^ +(latest|1\.3[4-8])/(stable|candidate):' "$W/snap" | while read -r n v d _; do row "$C" "microk8s snap" "${n%:}" "$v" "$(verdict "$v")"; row "$D" "microk8s snap ${n%:}" "$v" "$d"; done
echo "kindest/node, newest tags: $(get 'https://hub.docker.com/v2/repositories/kindest/node/tags?page_size=12&ordering=last_updated' | jq -r '[.results[]|.name+" "+.last_updated[0:10]]|join(", ")')"

echo "== 3. A new cluster, made the way the quick start says"
row "$N" tool "tool version" "API server says" "controller-manager image / own credentials" verdict
kv=$(gh_ repos/kubernetes-sigs/kind/releases/latest | jq -r .tag_name); get -o "$W/kind" https://kind.sigs.k8s.io/dl/$kv/kind-linux-amd64; chmod +x "$W/kind"; "$W/kind" version
"$W/kind" create cluster --name one --kubeconfig "$W/k" >"$W/l" 2>&1 || tail -5 "$W/l"; up --kubeconfig "$W/k"; v=$(api --kubeconfig "$W/k"); sleep 20
row "$N" kind "$kv" "$v" "$(kcm --kubeconfig "$W/k")" "$(verdict "$v")"; row "$D" "kube-apiserver in kind's default node" "$v" "$(kubectl --kubeconfig "$W/k" get --raw /version | jq -r .buildDate | cut -c1-10)"; "$W/kind" delete cluster --name one 2>/dev/null

get -o "$W/minikube" https://storage.googleapis.com/minikube/releases/latest/minikube-linux-amd64; chmod +x "$W/minikube"; mv_=$("$W/minikube" version --short)
export MINIKUBE_HOME=$W/mk; export KUBECONFIG=$W/mkc
"$W/minikube" start --driver=docker >"$W/l" 2>&1 || tail -8 "$W/l"; up; v=$(api); sleep 20
row "$N" minikube "$mv_" "$v" "$(kcm)" "$(verdict "$v")"; row "$D" "kube-apiserver in minikube's default" "$v" "$(kubectl get --raw /version | jq -r .buildDate | cut -c1-10)"; "$W/minikube" delete >/dev/null 2>&1
for o in stable latest; do "$W/minikube" start --driver=docker --kubernetes-version=$o >"$W/l" 2>&1 || tail -8 "$W/l"; up; v=$(api); row "$N" "minikube --kubernetes-version=$o" "$mv_" "$v" "$(kcm)" "$(verdict "$v")"; "$W/minikube" delete >/dev/null 2>&1; done

get https://raw.githubusercontent.com/k3d-io/k3d/main/install.sh | bash >"$W/l" 2>&1 || tail -5 "$W/l"; k3d version
k3d cluster create one --wait --timeout 180s >"$W/l" 2>&1 || tail -5 "$W/l"; up; v=$(api)
row "$N" k3d "$(k3d version | awk 'NR==1{print $3}')" "$v" "inside k3s" "$(verdict "$v")"; row "$D" "kube-apiserver in k3d's default" "$v" "$(kubectl get --raw /version | jq -r .buildDate | cut -c1-10)"; k3d cluster delete one >/dev/null 2>&1

get https://get.k3s.io | sudo sh - >"$W/l" 2>&1 || tail -5 "$W/l"; sudo cp /etc/rancher/k3s/k3s.yaml "$W/k3s"; sudo chmod 644 "$W/k3s"; up --kubeconfig "$W/k3s"; v=$(api --kubeconfig "$W/k3s")
a=$(sudo journalctl -u k3s --no-pager | grep -m1 'Running kube-controller-manager' | grep -oE -- '--use-service-account-credentials=[a-z]+')
row "$N" "k3s (get.k3s.io)" "$(k3s --version | awk 'NR==1{print $3}')" "$v" "inside k3s / ${a:--}" "$(verdict "$v")"; sudo /usr/local/bin/k3s-uninstall.sh >/dev/null 2>&1

get https://get.k0s.sh | sudo sh >"$W/l" 2>&1 || tail -5 "$W/l"; sudo k0s install controller --single >/dev/null 2>&1; sudo k0s start; for i in $(seq 1 40); do sudo k0s kubeconfig admin >"$W/k0" 2>/dev/null && [ -s "$W/k0" ] && break; sleep 3; done; up --kubeconfig "$W/k0"; v=$(api --kubeconfig "$W/k0")
a=$(sudo ps -ww -eo args | grep '[k]ube-controller-manager' | grep -m1 -oE -- '--use-service-account-credentials=[a-z]+'); row "$N" "k0s (get.k0s.sh)" "$(k0s version)" "$v" "own process / ${a:--}" "$(verdict "$v")"; sudo k0s stop; sudo k0s reset >/dev/null 2>&1

sudo snap install microk8s --classic >"$W/l" 2>&1 || tail -5 "$W/l"; sudo timeout 300 microk8s status --wait-ready --timeout 240 >/dev/null 2>&1; v=$(sudo microk8s kubectl get --raw /version | jq -r .gitVersion)
a=$(sudo grep -E 'use-service-account-credentials' /var/snap/microk8s/current/args/kube-controller-manager | tr -d '\n'); row "$D" "kube-apiserver in the MicroK8s snap" "$v" "$(sudo microk8s kubectl get --raw /version | jq -r .buildDate | cut -c1-10)"; row "$N" "MicroK8s (snap)" "$(snap list microk8s | awk 'NR==2{print $2}')" "$v" "inside kubelite / ${a:--}" "$(verdict "$v")"
mk() { local i; sudo timeout 300 microk8s status --wait-ready --timeout 240 >/dev/null 2>&1; for i in $(seq 1 30); do v=$(sudo microk8s kubectl get --raw /version 2>/dev/null | jq -r .gitVersion); [ -n "$v" ] && break; sleep 4; done; row "$U" "$1" "$v" "$(verdict "$v")"; }
row "$U" step "API server says" verdict
sudo snap refresh microk8s >"$W/l" 2>&1; tail -1 "$W/l"; mk "MicroK8s from the plain install: snap refresh microk8s"
sudo snap refresh microk8s --channel=1.36/stable >"$W/l" 2>&1 || tail -3 "$W/l"; sleep 20; mk "then snap refresh microk8s --channel=1.36/stable"
sudo snap refresh microk8s --channel=1.37/stable >"$W/l" 2>&1 || tail -3 "$W/l"; sleep 20; mk "then snap refresh microk8s --channel=1.37/stable"
sudo microk8s kubectl get nodes
sudo timeout 200 snap remove microk8s --purge >/dev/null 2>&1
sudo snap install microk8s --classic --channel=1.37/stable >"$W/l" 2>&1 || tail -3 "$W/l"; mk "new install: snap install microk8s --classic --channel=1.37/stable"; sudo timeout 200 snap remove microk8s --purge >/dev/null 2>&1

get https://get.rke2.io | sudo sh - >"$W/l" 2>&1 || tail -5 "$W/l"; sudo timeout 420 systemctl start rke2-server; sudo cp /etc/rancher/rke2/rke2.yaml "$W/rke2"; sudo chmod 644 "$W/rke2"; up --kubeconfig "$W/rke2"; v=$(api --kubeconfig "$W/rke2"); sleep 30
row "$N" "RKE2 (get.rke2.io)" "$(/usr/local/bin/rke2 --version | awk 'NR==1{print $3}')" "$v" "$(kcm --kubeconfig "$W/rke2")" "$(verdict "$v")"; sudo timeout 200 /usr/local/bin/rke2-uninstall.sh >/dev/null 2>&1

echo "== 4. Getting a fixed version: which commands change an affected cluster?"
"$W/minikube" start --driver=docker --kubernetes-version=v1.36.7 >"$W/l" 2>&1 || tail -8 "$W/l"; up; v=$(api); row "$U" "minikube start --kubernetes-version=v1.36.7 (to have an old one)" "$v" "$(verdict "$v")"
"$W/minikube" stop >/dev/null 2>&1; "$W/minikube" start >"$W/l" 2>&1; grep -iE 'available|upgrade' "$W/l"; up; v=$(api); row "$U" "minikube stop, then minikube start with the newest minikube" "$v" "$(verdict "$v")"
"$W/minikube" start --kubernetes-version=v1.37.4 >"$W/l" 2>&1 || tail -8 "$W/l"; up; v=$(api); row "$U" "minikube start --kubernetes-version=v1.37.4" "$v" "$(verdict "$v")"; "$W/minikube" delete >/dev/null 2>&1
if "$W/kind" create cluster --name two --image kindest/node:v1.37.4 --kubeconfig "$W/k" >"$W/l" 2>&1; then up --kubeconfig "$W/k"; v=$(api --kubeconfig "$W/k"); else tail -3 "$W/l"; v=; fi; row "$U" "kind create cluster --image kindest/node:v1.37.4" "${v:-failed}" "$(verdict "${v:-0}")"; "$W/kind" delete cluster --name two 2>/dev/null
if timeout 400 "$W/kind" build node-image v1.37.4 --image my-node:v1.37.4 >"$W/l" 2>&1 && "$W/kind" create cluster --name three --image my-node:v1.37.4 --kubeconfig "$W/k" >>"$W/l" 2>&1; then up --kubeconfig "$W/k"; v=$(api --kubeconfig "$W/k"); else tail -5 "$W/l"; v=; fi; row "$U" "kind build node-image v1.37.4, then create" "${v:-failed}" "$(verdict "${v:-0}")"; "$W/kind" delete cluster --name three 2>/dev/null

for i in rancher/k3s:v1.37.4-k3s1; do k3d cluster create two --image $i --wait --timeout 180s >"$W/l" 2>&1 || tail -5 "$W/l"; up; v=$(api); row "$U" "k3d cluster create --image $i" "${v:-failed}" "$(verdict "${v:-0}")"; k3d cluster delete two >/dev/null 2>&1; done

echo "== 5. The stopgap policy restrict-ownerreference-names was corrected on 10 December: which version is where?"
row "$P" place "resources line in that policy"
pol() { python3 -I -c 'import sys,re,html
t=sys.stdin.read(); t=html.unescape(re.sub(r"</?[a-zA-Z][^<>]*>","",t)) if "<html" in t.lower() else t; i=t.find("restrict-ownerreference-names"); m=re.search(r"resources:\s*\[[^\]]*\]",t[i:i+700]) if i>=0 else None
print(re.sub(r"\s+"," ",m.group(0)) if m else "policy not found")'; }
row "$P" "kubernetes issue 144790" "$(gh_ repos/kubernetes/kubernetes/issues/144790 | jq -r .body | pol)"
for u in https://seclists.org/oss-sec/2026/q4/1043 https://computingforgeeks.com/kubernetes-cve-2026-124275-126533-check-patch/; do row "$P" "$u" "$(curl -sSL -m 40 "$u" | pol)"; done

sudo rm -rf "$W"; date -u +"end %FT%TZ"
echo "== hash of results: $(cat "$S" "$C" "$N" "$U" "$P" | sha256sum | cut -c1-16)"
