#!/usr/bin/env bash
# Dirty Wrap (CVE-2026-145930): does the seccomp profile Microsoft published for AKS keep a pod away from kernel TLS on a node where tls is loaded?
# Normal calls only, no exploit code. Installs k3s and loads a kernel module ON THIS MACHINE: only a CI runner or a VM you will throw away.
# no-ktls.json is the profile from https://github.com/Azure/AKS/issues/6171 ("profile v2"), read 18 December 2026.
set -uo pipefail
cd "$(dirname "$0")"
[ "${CI:-}" = true ] || [ "${THROWAWAY_VM:-}" = 1 ] || { echo "Use a VM you can delete and set THROWAWAY_VM=1."; exit 1; }
OUT="$PWD/evidence/$(basename "${OUT:-local}")"; mkdir -p "$OUT"; R="$OUT/results.tsv"; : > "$R"; exec > >(tee "$OUT/run.log") 2>&1
rec(){ printf '%s\t%s\t%s\n' "$1" "$2" "$3" | tee -a "$R"; }
K="sudo k3s kubectl"
date -u; grep PRETTY_NAME /etc/os-release; uname -r; echo "network drivers: $(for d in /sys/class/net/*/device/driver; do basename $(readlink -f $d); done 2>/dev/null | sort -u | tr '\n' ' ')"
echo "tls at the start: $(grep '^tls ' /proc/modules || echo not loaded)"
curl -sfL https://get.k3s.io | sudo INSTALL_K3S_CHANNEL=stable INSTALL_K3S_EXEC="--disable traefik" sh - >/tmp/k3s.log 2>&1 || { cat /tmp/k3s.log; exit 1; }
for i in $(seq 60); do $K get nodes 2>/dev/null | grep -q ' Ready' && break; sleep 2; done; $K version | grep Server
sudo modprobe tls; rec node "tls module" "$(grep -q '^tls ' /proc/modules && echo loaded || echo not-loaded)"
for i in $(seq 60); do $K get serviceaccount default >/dev/null 2>&1 && break; sleep 2; done
openssl req -x509 -newkey rsa:2048 -nodes -days 2 -subj /CN=web.test -keyout /tmp/k -out /tmp/c 2>/dev/null; $K create secret tls web --cert=/tmp/c --key=/tmp/k >/dev/null; sudo rm -f /tmp/k
pod(){ # name, pod securityContext, container securityContext
  cat <<Y
apiVersion: v1
kind: Pod
metadata: { name: $1 }
spec:
  securityContext: { $2 }
  containers: [{ name: c, image: "python:3.13-alpine", command: [sleep, "86400"], securityContext: { ${3:-} } }]
---
Y
}
L='seccompProfile: { type: Localhost, localhostProfile: profiles/no-ktls.json }'; NR='runAsNonRoot: true, runAsUser: 65534'; CR='allowPrivilegeEscalation: false, capabilities: { drop: [ALL] }'
echo "== 1. A pod that names the profile before the file is on the node"
pod early "$L" | $K apply -f - >/dev/null; for i in $(seq 40); do s=$($K get pod early -o jsonpath='{.status.containerStatuses[0].state.waiting.reason}'); case "$s" in *Error*) break;; esac; sleep 2; done
rec missing-file "pod state" "${s:-running}"; $K describe pod early | grep -iE 'seccomp|Error:' | tail -1 | cut -c1-250
echo "== 2. The file is there"
sudo mkdir -p /var/lib/kubelet/seccomp/profiles; sudo cp no-ktls.json /var/lib/kubelet/seccomp/profiles/no-ktls.json
{ pod none ""; pod runtimedefault 'seccompProfile: { type: RuntimeDefault }'; pod profile "$L"; pod profile-restricted "$NR, $L" "$CR"; pod restricted "$NR, seccompProfile: { type: RuntimeDefault }" "$CR"; } | $K apply -f - >/dev/null
$K wait pod --all --for=condition=Ready --timeout=180s
for p in early none runtimedefault restricted profile profile-restricted; do while read -r l; do rec "$p" "${l%%: *}" "${l#*: }"; done < <($K exec -i $p -- python3 - < probe.py 2>&1); done
echo "== 3. nginx with kernel TLS switched on, without and with the profile"
for n in plain profile; do
  [ $n = profile ] && S="$L" || S=""
  cat <<Y | $K apply -f - >/dev/null
apiVersion: v1
kind: ConfigMap
metadata: { name: web }
data: { default.conf: "server { listen 9443 ssl; ssl_certificate /tls/tls.crt; ssl_certificate_key /tls/tls.key; ssl_conf_command Options KTLS; location / { return 200 ok; } }" }
---
apiVersion: v1
kind: Pod
metadata: { name: web-$n }
spec:
  securityContext: { $S }
  containers: [{ name: nginx, image: "nginx:1.29", volumeMounts: [{ name: conf, mountPath: /etc/nginx/conf.d }, { name: tls, mountPath: /tls }] }]
  volumes: [{ name: conf, configMap: { name: web } }, { name: tls, secret: { secretName: web } }]
Y
  $K wait pod web-$n --for=condition=Ready --timeout=180s >/dev/null; sleep 2; ip=$($K get pod web-$n -o jsonpath='{.status.podIP}')
  sw(){ $K exec web-$n -- cat /proc/net/tls_stat | awk '$1=="TlsTxSw"{print $2}'; }
  a=$(sw); rec "nginx-$n" "HTTPS" "$(curl -sk -m 10 https://$ip:9443/ || echo failed)"; b=$(sw); rec "nginx-$n" "used kernel TLS" "$([ "$a" = "$b" ] && echo no || echo yes)"
done
rec node "tls module at the end" "$(grep -q '^tls ' /proc/modules && echo loaded || echo not-loaded)"
rec node "card driver mlx5_core untouched" "$(grep -q '^mlx5_core ' /proc/modules && echo 'loaded' || echo 'not on this machine')"
echo "== done"; grep -v mlx5 "$R" | sha256sum
