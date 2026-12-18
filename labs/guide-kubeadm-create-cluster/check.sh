#!/usr/bin/env bash
# Follows the Kubernetes docs' "Installing kubeadm" and "Creating a cluster with kubeadm" (v1.38) word for word on the
# GitHub runner itself (a real Ubuntu machine with systemd), plus the two pages they send you to for the runtime.
# Guide: https://kubernetes.io/docs/setup/production-environment/tools/kubeadm/create-cluster-kubeadm/ (guide-as-read/)
# Anything marked [ours] is not in the guide. THROWAWAY MACHINES ONLY: it removes Docker and resets the firewall.
set -uo pipefail
cd "$(dirname "$0")"; LAB=$PWD
[ "${GITHUB_ACTIONS:-}" = true ] || { echo "refusing to run outside a throwaway GitHub runner"; exit 1; }
[ -f rerun.env ] && . ./rerun.env
TAB=${TAB:-debian}   # which "Installing kubeadm" tab: debian | binaries
OUT=${OUT:-evidence/local}; mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd)
exec > >(sed -u -E 's/[a-z0-9]{6}\.[a-z0-9]{16}/<token>/g' | tee "$OUT/run.log") 2>&1   # [ours] hide the throwaway join token
printf 'step\tcommand\texit\tguide_says\twhat_happened\n' > "$OUT/steps.tsv"
W=$(mktemp -d); cd "$W"

run() { echo; echo "## step $1 ($(date -u +%T))"; echo "\$ $2"; eval "$2"; RC=$?; echo "[exit $RC]"; }
note() { printf '%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4" "$5" >> "$OUT/steps.tsv"; echo "-> guide says: $4"; echo "-> happened:   $5"; }
latest() { curl -fsSLI --retry 3 -o /dev/null -w '%{url_effective}' "https://github.com/$1/releases/latest" | sed 's|.*/||'; }
stopif() { [ "$RC" = 0 ] || { echo "STOPPED at: $1"; diag; finish; exit 1; }; }
diag() { echo "--- [ours] diagnosis"; sudo systemctl --no-pager status kubelet containerd 2>&1 | head -60; sudo journalctl -u kubelet --no-pager -n 60 2>&1; sudo crictl ps -a 2>&1 | head -20; kubectl get pods -A -o wide 2>&1 | head -30; kubectl get events -A --sort-by=.lastTimestamp 2>&1 | tail -25; }
finish() { echo; echo '## summary'; cat "$OUT/steps.tsv"; echo "LAB COMPLETE $(date -u +%FT%TZ)"; }
netstate() { echo "br_netfilter loaded: $(lsmod | grep -c '^br_netfilter'); bridge-nf-call-iptables: $(cat /proc/sys/net/bridge/bridge-nf-call-iptables 2>/dev/null || echo 'no such setting'); ip_forward: $(cat /proc/sys/net/ipv4/ip_forward)"; }

echo "guide: https://kubernetes.io/docs/setup/production-environment/tools/kubeadm/install-kubeadm/ then .../create-cluster-kubeadm/"
echo "read: 2026-12-18, kubernetes/website main, blobs: $(cd "$LAB/guide-as-read" && for f in *.md; do echo -n "$f $(git hash-object "$f" | cut -c1-7); "; done)"
echo "tab: $TAB; run started $(date -u +%FT%TZ)"
{ . /etc/os-release; echo "$PRETTY_NAME"; uname -rm; nproc; free -m | sed -n 2p; stat -fc 'cgroup: %T' /sys/fs/cgroup; } | tee "$OUT/versions.txt"

echo; echo '## [ours] make the runner look like a fresh Ubuntu machine: no Docker, no containerd, no Kubernetes tools, no leftover firewall rules'
sudo systemctl stop docker.socket docker containerd 2>/dev/null
sudo apt-get purge -y $(dpkg-query -W -f '${Package} ${db:Status-Abbrev}\n' 2>/dev/null | awk '$2=="ii"{print $1}' | grep -E '^(docker|containerd|moby|podman|kube|cri-tools|runc)') >/dev/null 2>&1; echo "[purge exit $?]"
sudo rm -rf /etc/containerd /var/lib/containerd /etc/docker /etc/cni /opt/cni /etc/apt/sources.list.d/kubernetes.list /etc/apt/keyrings/kubernetes-apt-keyring.gpg "$HOME/.kube"
for t in kubectl kubeadm kubelet kind crictl containerd runc; do while p=$(command -v $t); do sudo rm -f "$p" && hash -r; done; done
sudo ip link del docker0 2>/dev/null
sudo iptables -P FORWARD ACCEPT; sudo iptables -F; sudo iptables -t nat -F; sudo iptables -X; sudo iptables -t nat -X
sudo modprobe -r br_netfilter; sudo sysctl -qw net.ipv4.ip_forward=0
netstate; ls /etc/sysctl.d /etc/modules-load.d

echo; echo "#### Installing kubeadm"
run 1 'uname -r'
run 2 'ip link'
run 2b 'sudo cat /sys/class/dmi/id/product_uuid | cut -c1-8'   # cut is ours
run 3 'nc 127.0.0.1 6443 -zv -w 2'
note 3 'nc 127.0.0.1 6443' $RC 'check if a port is open' "exit $RC (nothing listens yet)"
echo "swap before:"; swapon --show
run 4 'sudo swapoff -a'
note 4 'swapoff -a' $RC 'disable swapping temporarily' "swap devices left: $(swapon --show --noheadings | wc -l)"

echo; echo "#### Container runtimes page: IPv4 forwarding"
run 5 'cat <<EOT | sudo tee /etc/sysctl.d/k8s.conf
net.ipv4.ip_forward = 1
EOT'
run 5b 'sudo sysctl --system >/dev/null'
run 5c 'sysctl net.ipv4.ip_forward'
note 5 'ip_forward' $RC 'net.ipv4.ip_forward is set to 1' "$(sysctl -n net.ipv4.ip_forward)"

echo; echo "#### containerd getting-started, option 1 (official binaries), today's newest releases"
CV=$(latest containerd/containerd); RV=$(latest opencontainers/runc); PV=$(latest containernetworking/plugins); echo "containerd $CV, runc $RV, cni-plugins $PV" | tee -a "$OUT/versions.txt"
curl -fsSLO "https://github.com/containerd/containerd/releases/download/$CV/containerd-${CV#v}-linux-amd64.tar.gz"
curl -fsSLO "https://github.com/containerd/containerd/releases/download/$CV/containerd-${CV#v}-linux-amd64.tar.gz.sha256sum"; sha256sum -c "containerd-${CV#v}-linux-amd64.tar.gz.sha256sum"
run 6 "sudo tar Cxzvf /usr/local containerd-${CV#v}-linux-amd64.tar.gz"; stopif 'containerd archive'
sudo mkdir -p /usr/local/lib/systemd/system; sudo curl -fsSL -o /usr/local/lib/systemd/system/containerd.service https://raw.githubusercontent.com/containerd/containerd/main/containerd.service
run 6b 'sudo systemctl daemon-reload; sudo systemctl enable --now containerd'
curl -fsSLO "https://github.com/opencontainers/runc/releases/download/$RV/runc.amd64"; curl -fsSL "https://github.com/opencontainers/runc/releases/download/$RV/runc.sha256sum" | grep 'runc.amd64$' | sha256sum -c -
run 7 'sudo install -m 755 runc.amd64 /usr/local/sbin/runc'
curl -fsSLO "https://github.com/containernetworking/plugins/releases/download/$PV/cni-plugins-linux-amd64-$PV.tgz"; curl -fsSL "https://github.com/containernetworking/plugins/releases/download/$PV/cni-plugins-linux-amd64-$PV.tgz.sha256" | sha256sum -c -
if [ "$TAB" = debian ]; then run 8 "sudo mkdir -p /opt/cni/bin; sudo tar Cxzf /opt/cni/bin cni-plugins-linux-amd64-$PV.tgz"; fi   # the binaries tab installs its own pinned CNI plugins
run 9 'sudo mkdir -p /etc/containerd; containerd config default | sudo tee /etc/containerd/config.toml >/dev/null'
echo "in the default config:"; grep -nE "^version|SystemdCgroup|sandbox|disabled_plugins|bin_dir|io.containerd.cri.v1.runtime'.containerd.runtimes.runc" /etc/containerd/config.toml
echo '[ours] the edit the guide describes: SystemdCgroup = true under runc.options'
sudo sed -i 's/SystemdCgroup = false/SystemdCgroup = true/' /etc/containerd/config.toml; grep -n SystemdCgroup /etc/containerd/config.toml
run 10 'sudo systemctl restart containerd'; sleep 3
note 10 'containerd with systemd cgroup driver' $RC 'set SystemdCgroup = true and restart containerd' "containerd $(systemctl is-active containerd), SystemdCgroup lines: $(grep -c 'SystemdCgroup = true' /etc/containerd/config.toml)"

echo; echo "#### Installing kubeadm, kubelet and kubectl, tab: $TAB"
if [ "$TAB" = debian ]; then
run 11 'sudo apt-get update >/dev/null
# apt-transport-https may be a dummy package; if so, you can skip that package
sudo apt-get install -y apt-transport-https ca-certificates curl gpg | tail -3'
run 12 'curl -fsSL https://pkgs.k8s.io/core:/stable:/v1.38/deb/Release.key | sudo gpg --dearmor -o /etc/apt/keyrings/kubernetes-apt-keyring.gpg'
run 13 "echo 'deb [signed-by=/etc/apt/keyrings/kubernetes-apt-keyring.gpg] https://pkgs.k8s.io/core:/stable:/v1.38/deb/ /' | sudo tee /etc/apt/sources.list.d/kubernetes.list"
run 14 'sudo apt-get update | grep -i k8s
sudo apt-get install -y kubelet kubeadm kubectl
sudo apt-mark hold kubelet kubeadm kubectl'
else
run 11 'CNI_PLUGINS_VERSION="v1.3.0"
ARCH="amd64"
DEST="/opt/cni/bin"
sudo mkdir -p "$DEST"
curl -L "https://github.com/containernetworking/plugins/releases/download/${CNI_PLUGINS_VERSION}/cni-plugins-linux-${ARCH}-${CNI_PLUGINS_VERSION}.tgz" | sudo tar -C "$DEST" -xz'
run 12 'DOWNLOAD_DIR="/usr/local/bin"
sudo mkdir -p "$DOWNLOAD_DIR"'
run 13 'CRICTL_VERSION="v1.31.0"
ARCH="amd64"
curl -L "https://github.com/kubernetes-sigs/cri-tools/releases/download/${CRICTL_VERSION}/crictl-${CRICTL_VERSION}-linux-${ARCH}.tar.gz" | sudo tar -C $DOWNLOAD_DIR -xz'
run 14 'RELEASE="$(curl -sSL https://dl.k8s.io/release/stable.txt)"
ARCH="amd64"
cd $DOWNLOAD_DIR
sudo curl -L --remote-name-all https://dl.k8s.io/release/${RELEASE}/bin/linux/${ARCH}/{kubeadm,kubelet}
sudo chmod +x {kubeadm,kubelet}

RELEASE_VERSION="v0.16.2"
curl -sSL "https://raw.githubusercontent.com/kubernetes/release/${RELEASE_VERSION}/cmd/krel/templates/latest/kubelet/kubelet.service" | sed "s:/usr/bin:${DOWNLOAD_DIR}:g" | sudo tee /usr/lib/systemd/system/kubelet.service
sudo mkdir -p /usr/lib/systemd/system/kubelet.service.d
curl -sSL "https://raw.githubusercontent.com/kubernetes/release/${RELEASE_VERSION}/cmd/krel/templates/latest/kubeadm/10-kubeadm.conf" | sed "s:/usr/bin:${DOWNLOAD_DIR}:g" | sudo tee /usr/lib/systemd/system/kubelet.service.d/10-kubeadm.conf'
cd "$W"; echo '[ours] kubectl, with the commands of the linked Install Tools page'
curl -LO "https://dl.k8s.io/release/$(curl -L -s https://dl.k8s.io/release/stable.txt)/bin/linux/amd64/kubectl"; sudo install -o root -g root -m 0755 kubectl /usr/local/bin/kubectl
fi
hash -r; { kubeadm version -o short; kubelet --version; kubectl version --client; crictl --version; } 2>&1 | tee -a "$OUT/versions.txt"
note 14 "install kubelet kubeadm kubectl ($TAB tab)" $RC 'kubelet, kubeadm and kubectl for v1.38' "$(kubeadm version -o short), $(kubelet --version), $(kubectl version --client | head -1)"
run 15 'sudo systemctl enable --now kubelet'
sleep 35 # [ours] time to see the crashloop the guide describes
note 15 'systemctl enable --now kubelet' $RC 'The kubelet is now restarting every few seconds' "kubelet $(systemctl show kubelet -p ActiveState,SubState,NRestarts | tr '\n' ' ')"

echo; echo "#### Creating a cluster with kubeadm"
run 16 'ip route show'
echo '[ours] images kubeadm wants, next to the pause image in the containerd config and on the runtimes page (3.10)'; kubeadm config images list 2>&1
echo '[ours] Flannel is the pod network; its README asks for 10.244.0.0/16. Root because kubeadm needs it.'
run 17 'sudo kubeadm init --pod-network-cidr=10.244.0.0/16 2>&1 | tee "$OUT/kubeadm-init.txt"'
grep -q 'initialized successfully' "$OUT/kubeadm-init.txt"; RC=$?
sed -i -E 's/[a-z0-9]{6}\.[a-z0-9]{16}/<token>/g' "$OUT/kubeadm-init.txt"
note 17 'kubeadm init' $RC 'Your Kubernetes control-plane has initialized successfully!' "$(grep -m1 'initialized successfully' "$OUT/kubeadm-init.txt" || echo not seen); warnings: $(grep -c WARNING "$OUT/kubeadm-init.txt")"
stopif 'kubeadm init'
run 18 'mkdir -p $HOME/.kube
sudo cp -i /etc/kubernetes/admin.conf $HOME/.kube/config
sudo chown $(id -u):$(id -g) $HOME/.kube/config'
kubectl version | tee -a "$OUT/versions.txt"
kubectl get nodes -o wide; kubectl get pods --all-namespaces
sleep 20; note 18 'before the network add-on' 0 'Cluster DNS (CoreDNS) will not start up before a network is installed' "CoreDNS: $(kubectl get pods -n kube-system -l k8s-app=kube-dns --no-headers | awk '{print $3}' | sort | uniq -c | xargs)"
netstate
FV=$(latest flannel-io/flannel); echo "flannel $FV" | tee -a "$OUT/versions.txt"
if [ -n "${NETFILTER:-}" ]; then echo; echo '## what the add-on asks for: Flannel 0.28.11 README, "Flannel requires the br_netfilter module to start"'
run 19a 'sudo modprobe br_netfilter'; run 19b 'sudo sysctl -w net.bridge.bridge-nf-call-iptables=1'; netstate; fi
run 19 'kubectl apply -f https://github.com/flannel-io/flannel/releases/latest/download/kube-flannel.yml'
kubectl rollout status -n kube-flannel ds/kube-flannel-ds --timeout=180s; kubectl wait --for=condition=Ready node --all --timeout=180s; kubectl rollout status -n kube-system deploy/coredns --timeout=180s  # [ours] waits
run 20 'kubectl get pods --all-namespaces'
note 20 'kubectl get pods --all-namespaces' $RC 'CoreDNS Pod is Running, then the network works' "CoreDNS: $(kubectl get pods -n kube-system -l k8s-app=kube-dns --no-headers | awk '{print $2,$3}' | sort | uniq -c | xargs)"
kubectl logs -n kube-flannel ds/kube-flannel-ds --all-containers --prefix > "$OUT/flannel.log" 2>&1; kubectl logs -n kube-flannel ds/kube-flannel-ds --previous 2>&1 | tail -5  # [ours]
NODE=$(kubectl get nodes -o jsonpath='{.items[0].metadata.name}')
run 21 'kubectl taint nodes --all node-role.kubernetes.io/control-plane-'
note 21 'kubectl taint' $RC 'node "test-01" untainted' "taints left: $(kubectl get node "$NODE" -o jsonpath='{.spec.taints}')"
run 22 'kubectl label nodes --all node.kubernetes.io/exclude-from-external-load-balancers-'
note 22 'kubectl label' $RC 'removes the label' "label there: $(kubectl get node "$NODE" -o json | grep -c exclude-from-external)"

echo; echo '## [ours] does the cluster do its job? a pod asks cluster DNS and calls a Service, on this one node'
I=registry.k8s.io/e2e-test-images/agnhost:2.53
kubectl create deployment web --image=$I --replicas=2 -- /agnhost netexec --http-port=8080; kubectl expose deployment web --port=80 --target-port=8080
kubectl run tester --image=$I --restart=Never -- pause; kubectl rollout status deploy/web --timeout=180s; kubectl wait pod/tester --for=condition=Ready --timeout=180s; sleep 5
probe() { local d=0 s=0 p=0 i ip svc; ip=$(kubectl get pods -l app=web -o jsonpath='{.items[0].status.podIP}'); svc=$(kubectl get svc web -o jsonpath='{.spec.clusterIP}')
  for i in $(seq 1 10); do
    timeout 20 kubectl exec tester -- dig +time=2 +tries=1 +short web.default.svc.cluster.local 2>/dev/null | grep -qE '^[0-9.]+$' && d=$((d+1))
    timeout 20 kubectl exec tester -- curl -s -m 3 "http://$svc/hostname" 2>/dev/null | grep -q '^web-' && s=$((s+1))
    timeout 20 kubectl exec tester -- curl -s -m 3 "http://$ip:8080/hostname" 2>/dev/null | grep -q '^web-' && p=$((p+1))
  done; echo "DNS $d/10, Service IP $s/10, pod IP $p/10"; }
netstate; kubectl logs -n kube-system ds/kube-proxy 2>&1 | grep -iE 'proxier|mode|nftables|iptables' | head -8
kubectl logs -n kube-flannel ds/kube-flannel-ds 2>&1 | grep -iE 'br_netfilter|bridge-nf|warn' | head -5
P1=$(probe); note O1 '[ours] pod to DNS, Service and pod, same node' - '(not in the guide; the guide only checks that CoreDNS is Running)' "$P1; $(netstate)"
kubectl exec tester -- dig +time=2 +tries=1 web.default.svc.cluster.local 2>&1 | tail -12
if [ -z "${NETFILTER:-}" ]; then
echo; echo '## [ours] same test with br_netfilter loaded, as the Flannel README asks'
sudo modprobe br_netfilter; sudo sysctl -w net.bridge.bridge-nf-call-iptables=1; sleep 2
P2=$(probe); note O2 '[ours] the same with br_netfilter on' - '(Flannel README)' "$P2; $(netstate)"
fi
kubectl get pods -A -o wide; kubectl get nodes

echo; echo "#### Clean up"
run 23 "kubectl drain $NODE --delete-emptydir-data --force --ignore-daemonsets"
note 23 'kubectl drain' $RC 'the node is empty' "pods left outside kube-system/kube-flannel: $(kubectl get pods -A --field-selector=spec.nodeName="$NODE" --no-headers | grep -vcE '^kube-(system|flannel)')"
echo '[ours] --force answers the "are you sure" question'
run 24 'sudo kubeadm reset --force'
note 24 'kubeadm reset' $RC 'best-effort clean up of the control plane' "kube processes left: $(pgrep -c 'kube|etcd'); /etc/kubernetes/manifests: $(sudo ls /etc/kubernetes/manifests 2>/dev/null | wc -l) files; /etc/cni/net.d: $(sudo ls /etc/cni/net.d 2>/dev/null | xargs)"
run 25 'sudo iptables -F && sudo iptables -t nat -F && sudo iptables -t mangle -F && sudo iptables -X'
note 25 'iptables flush' $RC 'reset iptables' "filter/nat rules with KUBE left: $(sudo iptables-save | grep -c KUBE)"

echo; echo '#### "If you wish to start over, run kubeadm init", this time as the root user with KUBECONFIG=/etc/kubernetes/admin.conf'
run 26 'sudo kubeadm init --pod-network-cidr=10.244.0.0/16 2>&1 | tee "$OUT/kubeadm-init-again.txt"'; grep -q 'initialized successfully' "$OUT/kubeadm-init-again.txt"; RC=$?
sed -i -E 's/[a-z0-9]{6}\.[a-z0-9]{16}/<token>/g' "$OUT/kubeadm-init-again.txt"
K() { sudo env KUBECONFIG=/etc/kubernetes/admin.conf "$(command -v kubectl)" "$@"; }
K apply -f https://github.com/flannel-io/flannel/releases/latest/download/kube-flannel.yml >/dev/null; K wait --for=condition=Ready node --all --timeout=180s; K rollout status -n kube-system deploy/coredns --timeout=180s
note 26 'kubeadm init again' $RC 'start over with kubeadm init' "$(grep -m1 'initialized successfully' "$OUT/kubeadm-init-again.txt" || echo not seen); CoreDNS: $(K get pods -n kube-system -l k8s-app=kube-dns --no-headers | awk '{print $2,$3}' | sort | uniq -c | xargs)"
K get pods -A
finish
