#!/usr/bin/env bash
# Dirty Wrap (CVE-2026-145930): can a pod keep RuntimeDefault and still be refused kernel TLS, on a node where the tls module is loaded?
# Normal calls only, no exploit code. Installs k3s and loads a kernel module ON THIS MACHINE: only a CI runner or a VM you will throw away.
set -uo pipefail
cd "$(dirname "$0")"
[ "${CI:-}" = true ] || [ "${THROWAWAY_VM:-}" = 1 ] || { echo "Use a VM you can delete and set THROWAWAY_VM=1."; exit 1; }
OUT="$PWD/evidence/$(basename "${OUT:-local}")"; mkdir -p "$OUT"; R="$OUT/results.tsv"; : > "$R"; exec > >(tee "$OUT/run.log") 2>&1
rec(){ printf '%s\t%s\t%s\n' "$1" "$2" "$3" | tee -a "$R"; }
K="sudo k3s kubectl"; P=/var/lib/kubelet/seccomp/profiles; W=$(mktemp -d)
date -u; grep PRETTY_NAME /etc/os-release; uname -r; echo "tls at the start: $(grep '^tls ' /proc/modules || echo not loaded)"
python3 make_profile.py --selftest || exit 1
curl -sfL https://get.k3s.io | sudo INSTALL_K3S_CHANNEL=stable INSTALL_K3S_EXEC="--disable traefik" sh - >"$W/k3s.log" 2>&1 || { cat "$W/k3s.log"; exit 1; }
for i in $(seq 60); do $K get nodes 2>/dev/null | grep -q ' Ready' && break; sleep 2; done
for i in $(seq 60); do $K get serviceaccount default >/dev/null 2>&1 && break; sleep 2; done
$K get nodes -o wide; sudo k3s --version | head -1
sudo modprobe tls; rec node "tls module" "$(grep -q '^tls ' /proc/modules && echo loaded || echo not-loaded)"
pod(){ # name, seccompProfile, image
  local s=""; [ -n "$2" ] && s="seccompProfile: { $2 }"
  cat <<Y
apiVersion: v1
kind: Pod
metadata: { name: $1 }
spec:
  containers: [{ name: c, image: "${3:-python:3.13-alpine}", command: [sleep, "86400"], securityContext: { $s } }]
---
Y
}
L(){ echo "type: Localhost, localhostProfile: profiles/$1.json"; }
echo "== 1. Copy the node's own RuntimeDefault and make the new profile from it"
pod runtimedefault "type: RuntimeDefault" | $K apply -f - >/dev/null; $K wait pod/runtimedefault --for=condition=Ready --timeout=180s
id=$($K get pod runtimedefault -o jsonpath='{.status.containerStatuses[0].containerID}'); id=${id#containerd://}
sudo k3s crictl inspect "$id" > "$W/inspect.json"
python3 make_profile.py < "$W/inspect.json" > "$OUT/runtime-default-no-ktls.json" || exit 1
python3 - "$OUT" "$W" <<'PY'
import json, sys
out, w = sys.argv[1:]
d = json.load(open(w + "/inspect.json"))["info"]["runtimeSpec"]["linux"]["seccomp"]
new = json.load(open(out + "/runtime-default-no-ktls.json"))
names = lambda p: {n for r in p["syscalls"] for n in r["names"]}
print("calls RuntimeDefault names:", len(names(d)), "| the new profile:", len(names(new)), "| gone:", sorted(names(d) - names(new)), "| added:", sorted(names(new) - names(d)))
# What most people would try first: leave RuntimeDefault as it is and add the refusal next to it.
for f, code in (("naive", 1), ("naive-eacces", 13)):
    n = json.loads(json.dumps(d)); n["syscalls"].append({"names": ["setsockopt"], "action": "SCMP_ACT_ERRNO", "errnoRet": code, "args": [
        {"index": 1, "value": 4294967295, "valueTwo": 6, "op": "SCMP_CMP_MASKED_EQ"}, {"index": 2, "value": 4294967295, "valueTwo": 31, "op": "SCMP_CMP_MASKED_EQ"}]})
    json.dump(n, open(f"{w}/{f}.json", "w"))
PY
sha256sum "$OUT/runtime-default-no-ktls.json"
sudo mkdir -p $P; sudo cp "$OUT/runtime-default-no-ktls.json" "$W/naive.json" "$W/naive-eacces.json" ../dirty-wrap-seccomp-profile/no-ktls.json $P/
echo "== 2. The same small program in a pod of each kind"
{ pod none ""; pod microsoft "$(L no-ktls)"; pod naive "$(L naive)"; pod naive-eacces "$(L naive-eacces)"; pod combined "$(L runtime-default-no-ktls)"
  pod runtimedefault-32bit "type: RuntimeDefault" i386/python:3.13-alpine; pod combined-32bit "$(L runtime-default-no-ktls)" i386/python:3.13-alpine; } | $K apply -f - >/dev/null
$K wait pod --all --for=condition=Ready --timeout=240s; $K get pods
for p in none runtimedefault microsoft naive naive-eacces combined runtimedefault-32bit combined-32bit; do
  while read -r l; do rec "$p" "${l%%: *}" "${l#*: }"; done < <($K exec -i $p -- python3 - < probe.py 2>&1); done
echo "== 3. Ordinary programs, with RuntimeDefault and with the new profile"
openssl req -x509 -newkey rsa:2048 -nodes -days 2 -subj /CN=web.test -keyout "$W/k" -out "$W/c" 2>/dev/null; $K create secret tls web --cert="$W/c" --key="$W/k" >/dev/null
for n in runtimedefault combined; do
  [ $n = combined ] && S="$(L runtime-default-no-ktls)" || S="type: RuntimeDefault"
  cat <<Y | $K apply -f - >/dev/null
apiVersion: v1
kind: ConfigMap
metadata: { name: web }
data: { default.conf: "server { listen 9443 ssl; ssl_certificate /tls/tls.crt; ssl_certificate_key /tls/tls.key; ssl_conf_command Options KTLS; location / { return 200 ok; } }" }
---
apiVersion: v1
kind: Pod
metadata: { name: apps-$n }
spec:
  securityContext: { seccompProfile: { $S } }
  containers:
  - { name: nginx, image: "nginx:1.29", volumeMounts: [{ name: conf, mountPath: /etc/nginx/conf.d }, { name: tls, mountPath: /tls }] }
  - { name: postgres, image: "postgres:18", env: [{ name: POSTGRES_PASSWORD, value: lab }] }
  - { name: redis, image: "redis:8" }
  - { name: node, image: "node:24-alpine", command: [node, -e, "require('http').createServer((q,s)=>s.end('ok')).listen(8081)"] }
  volumes: [{ name: conf, configMap: { name: web } }, { name: tls, secret: { secretName: web } }]
Y
  $K wait pod apps-$n --for=condition=Ready --timeout=240s; ip=$($K get pod apps-$n -o jsonpath='{.status.podIP}'); x="$K exec apps-$n -c"
  for i in $(seq 30); do $x postgres -- pg_isready -h 127.0.0.1 >/dev/null 2>&1 && break; sleep 2; done
  sw(){ $x nginx -- cat /proc/net/tls_stat | awk '$1=="TlsTxSw"{print $2}'; }
  a=$(sw); rec "apps-$n" "nginx over HTTPS" "$(curl -sk -m 10 https://$ip:9443/ || echo failed)"; b=$(sw); rec "apps-$n" "nginx used kernel TLS" "$([ "$a" = "$b" ] && echo no || echo yes)"
  rec "apps-$n" "postgres, 1 + 1" "$($x postgres -- env PGPASSWORD=lab psql -h 127.0.0.1 -U postgres -Atc 'select 1+1' 2>&1 | tail -1)"
  rec "apps-$n" "redis, ping" "$($x redis -- redis-cli ping 2>&1 | tail -1)"; rec "apps-$n" "node over HTTP" "$(curl -s -m 10 http://$ip:8081/ || echo failed)"
  rec "apps-$n" "restarts" "$($K get pod apps-$n -o jsonpath='{.status.containerStatuses[*].restartCount}')"
done
rec node "tls module at the end" "$(grep -q '^tls ' /proc/modules && echo loaded || echo not-loaded)"
echo "== done"; sha256sum "$R"
