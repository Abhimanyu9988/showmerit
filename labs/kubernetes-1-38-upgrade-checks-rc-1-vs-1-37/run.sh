#!/usr/bin/env bash
# Kubernetes 1.38 upgrade checks: the same steps on Kubernetes 1.37.4 and on 1.38.0, on throwaway kind clusters.
# NEW=v1.38.0-rc.1 bash check.sh repeats the 13 Dec 2026 run on the release candidate.
# No cloud account. Needs Docker, curl and jq; kind and both kubectl versions are downloaded into ./bin.
# Every result goes to $OUT (run.log, results.tsv and the raw files each row points to).
set -uo pipefail
export LC_ALL=C
cd "$(dirname "$0")"
OLD=${OLD:-v1.37.4}
NEW=${NEW:-v1.38.0}
KIND_VERSION=${KIND_VERSION:-v0.33.0}
OUT=${OUT:-evidence/local}
mkdir -p "$OUT" bin
OUT=$(cd "$OUT" && pwd)
# Start clean, so a file from an older run in the same folder can't be mistaken for this run's.
case "$OUT" in "$PWD"/evidence/?*) find "$OUT" -mindepth 1 -maxdepth 1 -type f -delete ;; esac
exec > >(tee "$OUT/run.log") 2>&1
export PATH="$PWD/bin:$PATH"
T0=$(date +%s)
el() { echo "$(( $(date +%s) - T0 ))s"; }
say() { echo; echo "== [$(el)] $*"; }
row() { printf '%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4" "$5" | tee -a "$OUT/results.tsv"; }
printf 'check\tversion\tresult\tdetail\tfile\n' > "$OUT/results.tsv"

for t in docker curl jq; do command -v "$t" >/dev/null || { echo "missing: $t"; exit 1; }; done

# ---- tools --------------------------------------------------------------------------------------------------------
say "downloading kind $KIND_VERSION and kubectl $OLD / $NEW"
[ -x bin/kind ] || curl -fsSLo bin/kind "https://github.com/kubernetes-sigs/kind/releases/download/$KIND_VERSION/kind-linux-amd64"
for v in "$OLD" "$NEW"; do
  [ -x "bin/kubectl-$v" ] || curl -fsSLo "bin/kubectl-$v" "https://dl.k8s.io/release/$v/bin/linux/amd64/kubectl"
done
chmod +x bin/*
{ echo "kind: $(kind version)"; for v in "$OLD" "$NEW"; do echo "kubectl-$v: $("bin/kubectl-$v" version --client 2>&1 | head -1)"; done; docker version --format 'docker server {{.Server.Version}}'; uname -r; stat -fc 'cgroup fs: %T' /sys/fs/cgroup; } | tee "$OUT/versions.txt"

# ---- what the Kubernetes project itself says about this release, and its published checksums ---------------------------
say "release record for $NEW"
bash release-source.sh "$NEW" "$OUT"
for v in "$OLD" "$NEW"; do
  want=$(curl -fsSL "https://dl.k8s.io/release/$v/bin/linux/amd64/kubectl.sha256"); got=$(sha256sum "bin/kubectl-$v" | cut -d' ' -f1)
  row "sha256:kubectl" "$v" "$([ -n "$want" ] && [ "$want" = "$got" ] && echo match || echo MISMATCH)" "$got" "versions.txt"
done

# ---- node images: built by kind from the official release tarballs ---------------------------------------------------
img() { echo "showmerit/kind-node:$1"; }
build_image() {
  local v=$1
  docker image inspect "$(img "$v")" >/dev/null 2>&1 && return 0
  say "building kind node image for $v"
  kind build node-image --type release "$v" --image "$(img "$v")" > "$OUT/build-$v.log" 2>&1 \
    || kind build node-image --type url "https://dl.k8s.io/$v/kubernetes-server-linux-amd64.tar.gz" --image "$(img "$v")" >> "$OUT/build-$v.log" 2>&1
  local rc=$?; tail -5 "$OUT/build-$v.log"; return $rc
}
for v in "$OLD" "$NEW"; do
  build_image "$v" && row node-image "$v" built "$(docker image inspect "$(img "$v")" --format '{{.Size}}') bytes" "build-$v.log" \
    || { row node-image "$v" FAILED "see log" "build-$v.log"; echo "cannot continue without both images"; exit 1; }
  # the binaries inside the node image are the ones the project published
  for b in kubelet kubeadm; do
    want=$(curl -fsSL "https://dl.k8s.io/release/$v/bin/linux/amd64/$b.sha256"); got=$(docker run --rm --entrypoint sha256sum "$(img "$v")" "/usr/bin/$b" | cut -d' ' -f1)
    row "sha256:$b" "$v" "$([ -n "$want" ] && [ "$want" = "$got" ] && echo match || echo MISMATCH)" "$got" "build-$v.log"
  done
done

# ---- cluster helper: create, record outcome, keep logs ---------------------------------------------------------------
# mkcluster <name> <version> <kind config file>; prints nothing on success, writes outcome rows
mkcluster() {
  local name=$1 v=$2 cfg=$3 t s rc
  kind delete cluster --name "$name" >/dev/null 2>&1
  s=$(date +%s)
  kind create cluster --name "$name" --image "$(img "$v")" --config "$cfg" --wait 180s --retain > "$OUT/create-$name.log" 2>&1
  rc=$?; t=$(( $(date +%s) - s ))
  local node="$name-control-plane"
  docker exec "$node" journalctl -u kubelet --no-pager 2>/dev/null | tail -400 > "$OUT/kubelet-$name.log"
  docker exec "$node" cat /var/lib/kubelet/config.yaml > "$OUT/kubelet-config-$name.yaml" 2>/dev/null
  docker exec "$node" sh -c 'containerd --version' > "$OUT/containerd-$name.txt" 2>&1
  if [ $rc = 0 ]; then
    row "create:$name" "$v" ok "${t}s, node $(kubectl --context "kind-$name" get node -o jsonpath='{.items[0].status.conditions[?(@.type=="Ready")].status}') ready" "create-$name.log"
  else
    row "create:$name" "$v" FAILED "${t}s; $(grep -m1 -iE 'error|fail' "$OUT/create-$name.log" | cut -c1-160)" "create-$name.log"
  fi
  echo "kubelet cgroup lines ($name):"; grep -iE 'cgroup ?driver|cgroupDriver|RuntimeConfig|LegacyCgroup|unrecognized feature gate|feature gate' "$OUT/kubelet-$name.log" | head -8
  return $rc
}
drop() { kind delete cluster --name "$1" >/dev/null 2>&1; }

# ---- check 1: does a cluster come up with kind's own defaults? ---------------------------------------------------------
say "check 1: default cluster on each version"
cat > "$OUT/kind-default.yaml" <<'EOF'
kind: Cluster
apiVersion: kind.x-k8s.io/v1alpha4
nodes:
- role: control-plane
EOF
mkcluster k137 "$OLD" "$OUT/kind-default.yaml"
NEWCL=""
if mkcluster k138 "$NEW" "$OUT/kind-default.yaml"; then NEWCL=k138; else
  # 1.38 note: the kubelet rejects the cgroupDriver field unless LegacyCgroupDriverFallback is on. Try both ways out.
  say "check 1b: 1.38 without cgroupDriver in the kubelet config"
  cat > "$OUT/kind-no-cgroupdriver.yaml" <<'EOF'
kind: Cluster
apiVersion: kind.x-k8s.io/v1alpha4
kubeadmConfigPatchesJSON6902:
- group: kubelet.config.k8s.io
  version: v1beta1
  kind: KubeletConfiguration
  patch: |
    - op: remove
      path: /cgroupDriver
nodes:
- role: control-plane
EOF
  drop k138
  if mkcluster k138b "$NEW" "$OUT/kind-no-cgroupdriver.yaml"; then NEWCL=k138b; else
    say "check 1c: 1.38 with LegacyCgroupDriverFallback=true"
    cat > "$OUT/kind-legacy-fallback.yaml" <<'EOF'
kind: Cluster
apiVersion: kind.x-k8s.io/v1alpha4
featureGates:
  LegacyCgroupDriverFallback: true
nodes:
- role: control-plane
EOF
    drop k138b
    mkcluster k138c "$NEW" "$OUT/kind-legacy-fallback.yaml" && NEWCL=k138c
  fi
fi
for f in "$OUT"/kubelet-config-k13*.yaml; do echo "$(basename "$f"): $(grep -E '^cgroupDriver' "$f" || echo 'no cgroupDriver line')"; done
[ -n "$NEWCL" ] || { echo "no 1.38 cluster came up; stopping"; drop k137; exit 1; }
O="kind-k137"; N="kind-$NEWCL"
kc_old() { "bin/kubectl-$OLD" --context "$O" "$@"; }
kc_new() { "bin/kubectl-$NEW" --context "$N" "$@"; }
for c in "$O" "$N"; do "bin/kubectl-$NEW" --context "$c" version -o json > "$OUT/server-version-$c.json" 2>&1; done
row server "$OLD" "$(jq -r .serverVersion.gitVersion "$OUT/server-version-$O.json")" "context $O" "server-version-$O.json"
row server "$NEW" "$(jq -r .serverVersion.gitVersion "$OUT/server-version-$N.json")" "context $N" "server-version-$N.json"

# ---- check 2: feature gates, as each API server and kubelet report them --------------------------------------------------
say "check 2: feature gates reported by kube-apiserver and kubelet"
gates() { # <kubectl fn> <out prefix>
  "$1" get --raw /metrics | grep '^kubernetes_feature_enabled' | sed -E 's/.*name="([^"]+)",stage="([^"]*)"\} ([0-9]+)/\1\t\2\t\3/' | sort > "$OUT/$2-apiserver-gates.tsv"
  local node; node=$("$1" get node -o jsonpath='{.items[0].metadata.name}')
  "$1" get --raw "/api/v1/nodes/$node/proxy/metrics" | grep '^kubernetes_feature_enabled' | sed -E 's/.*name="([^"]+)",stage="([^"]*)"\} ([0-9]+)/\1\t\2\t\3/' | sort > "$OUT/$2-kubelet-gates.tsv"
}
gates kc_old old; gates kc_new new
for comp in apiserver kubelet; do
  o="$OUT/old-$comp-gates.tsv"; n="$OUT/new-$comp-gates.tsv"
  cut -f1 "$o" | sort > /tmp/o.$$; cut -f1 "$n" | sort > /tmp/n.$$
  comm -23 /tmp/o.$$ /tmp/n.$$ > "$OUT/gates-removed-$comp.txt"
  comm -13 /tmp/o.$$ /tmp/n.$$ > "$OUT/gates-added-$comp.txt"
  join -t $'\t' "$o" "$n" | awk -F'\t' '$2!=$4{print $1"\t"($2==""?"GA":$2)" -> "($4==""?"GA":$4)}' > "$OUT/gates-stage-changed-$comp.tsv"
  row "gates:$comp" "$OLD->$NEW" "$(wc -l < "$o") -> $(wc -l < "$n")" "removed $(wc -l < "$OUT/gates-removed-$comp.txt"), added $(wc -l < "$OUT/gates-added-$comp.txt"), stage changed $(wc -l < "$OUT/gates-stage-changed-$comp.tsv")" "gates-removed-$comp.txt"
  echo "--- $comp gates removed in $NEW:"; cat "$OUT/gates-removed-$comp.txt"
  echo "--- $comp gates added in $NEW:"; cat "$OUT/gates-added-$comp.txt"
  echo "--- $comp gates whose stage changed:"; cat "$OUT/gates-stage-changed-$comp.tsv"
done
rm -f /tmp/o.$$ /tmp/n.$$
for g in PodLevelResources DRAPartitionableDevices EvictionRequestAPI LegacyCgroupDriverFallback ExcludeAdmissionWebhookVirtualResources; do
  row "gate:$g" "$OLD" "$(awk -F'\t' -v g=$g '$1==g{print ($2==""?"GA":$2)" enabled="$3}' "$OUT/old-apiserver-gates.tsv" "$OUT/old-kubelet-gates.tsv" | sort -u | tr '\n' ' ')" "apiserver+kubelet" "old-apiserver-gates.tsv"
  row "gate:$g" "$NEW" "$(awk -F'\t' -v g=$g '$1==g{print ($2==""?"GA":$2)" enabled="$3}' "$OUT/new-apiserver-gates.tsv" "$OUT/new-kubelet-gates.tsv" | sort -u | tr '\n' ' ')" "apiserver+kubelet" "new-apiserver-gates.tsv"
done

# ---- check 3: kubectl exec and the removed WebSocket opt-out variable -------------------------------------------------
say "check 3: kubectl exec / port-forward with KUBECTL_REMOTE_COMMAND_WEBSOCKETS=false"
for c in "$O" "$N"; do
  "bin/kubectl-$NEW" --context "$c" run shell --image=busybox:1.36.1 --restart=Never -- sleep 600 >/dev/null
  "bin/kubectl-$NEW" --context "$c" wait --for=condition=Ready pod/shell --timeout=120s >/dev/null
done
proto() { # what the client asked for in the Upgrade header
  local ws spdy; ws=$(grep -ciE 'Sec-Websocket-Protocol' "$1"); spdy=$(grep -ciE 'X-Stream-Protocol-Version' "$1")
  if [ "$ws" -gt 0 ] && [ "$spdy" -gt 0 ]; then echo "websocket-then-spdy"; elif [ "$ws" -gt 0 ]; then echo websocket; elif [ "$spdy" -gt 0 ]; then echo spdy; else echo unknown; fi
}
for kv in "$OLD" "$NEW"; do
  for c in "$O" "$N"; do
    for setting in unset false; do
      f="exec-kubectl-$kv-on-$c-ws-$setting.log"
      if [ $setting = unset ]; then
        "bin/kubectl-$kv" --context "$c" exec shell -v=9 -- echo exec-ok > "$OUT/$f" 2>&1; rc=$?
      else
        KUBECTL_REMOTE_COMMAND_WEBSOCKETS=false "bin/kubectl-$kv" --context "$c" exec shell -v=9 -- echo exec-ok > "$OUT/$f" 2>&1; rc=$?
      fi
      row "exec:WEBSOCKETS=$setting" "kubectl $kv -> ${c#kind-}" "rc=$rc $(grep -c '^exec-ok' "$OUT/$f")x exec-ok" "protocol $(proto "$OUT/$f")" "$f"
    done
  done
done
for kv in "$OLD" "$NEW"; do
  for setting in unset false; do
    f="portforward-kubectl-$kv-ws-$setting.log"
    if [ $setting = unset ]; then
      ( timeout 8 "bin/kubectl-$kv" --context "$N" port-forward pod/shell 18080:8080 -v=9 > "$OUT/$f" 2>&1 & )
    else
      ( KUBECTL_PORT_FORWARD_WEBSOCKETS=false timeout 8 "bin/kubectl-$kv" --context "$N" port-forward pod/shell 18080:8080 -v=9 > "$OUT/$f" 2>&1 & )
    fi
    sleep 3; curl -s -m 2 http://127.0.0.1:18080/ >/dev/null 2>&1; sleep 6
    row "port-forward:WEBSOCKETS=$setting" "kubectl $kv -> ${N#kind-}" "$(grep -m1 -oE 'Forwarding from 127\.0\.0\.1:18080' "$OUT/$f" || echo 'no listener')" "protocol $(proto "$OUT/$f")" "$f"
  done
done

# ---- check 4: kuberc credential plugin allowlist, `name` vs `command` ---------------------------------------------------
say "check 4: kuberc allowlist entry with name vs command, v1beta1 vs v1"
mk_kuberc() { # <apiVersion> <key> <file>
  cat > "$3" <<EOF
apiVersion: $1
kind: Preference
credentialPluginPolicy: Allowlist
credentialPluginAllowlist:
- $2: showmerit-cred-plugin
EOF
}
for api in kubectl.config.k8s.io/v1beta1 kubectl.config.k8s.io/v1; do
  for key in name command; do
    rc_file="$OUT/kuberc-${api##*/}-$key.yaml"; mk_kuberc "$api" "$key" "$rc_file"
    for kv in "$OLD" "$NEW"; do
      f="kuberc-${api##*/}-$key-kubectl-$kv.log"
      "bin/kubectl-$kv" --context "$N" --kuberc "$rc_file" get ns kube-system -o name > "$OUT/$f" 2>&1; rc=$?
      row "kuberc:${api##*/}:$key" "kubectl $kv" "rc=$rc" "$(grep -v '^namespace/' "$OUT/$f" | head -2 | tr '\n' ' ' | cut -c1-200)" "$f"
    done
  done
done

# ---- check 5: admission webhook rule naming SubjectAccessReview ---------------------------------------------------------
say "check 5: webhook configuration that names subjectaccessreviews"
cat > "$OUT/webhook-sar.yaml" <<'EOF'
apiVersion: admissionregistration.k8s.io/v1
kind: ValidatingWebhookConfiguration
metadata:
  name: showmerit-sar-check
webhooks:
- name: sar.showmerit.example.com
  admissionReviewVersions: ["v1"]
  sideEffects: None
  failurePolicy: Ignore
  timeoutSeconds: 2
  clientConfig:
    url: https://127.0.0.1:1/never-called
  rules:
  - apiGroups: ["authorization.k8s.io"]
    apiVersions: ["v1"]
    operations: ["CREATE"]
    resources: ["subjectaccessreviews"]
EOF
for c in "$O" "$N"; do
  f="webhook-sar-${c#kind-}.log"
  "bin/kubectl-$NEW" --context "$c" apply -f "$OUT/webhook-sar.yaml" > "$OUT/$f" 2>&1; rc=$?
  row "webhook:subjectaccessreviews" "${c#kind-}" "rc=$rc" "$(grep -iE 'warning' "$OUT/$f" | head -1 | cut -c1-220)" "$f"
  "bin/kubectl-$NEW" --context "$c" delete validatingwebhookconfiguration showmerit-sar-check >/dev/null 2>&1
done

# ---- check 6: Pod-level resources -------------------------------------------------------------------------------------
say "check 6: a Pod with pod-level CPU and memory"
cat > "$OUT/pod-level.yaml" <<'EOF'
apiVersion: v1
kind: Pod
metadata:
  name: pod-level
spec:
  resources:
    requests: { cpu: 100m, memory: 64Mi }
    limits: { cpu: 200m, memory: 64Mi }
  containers:
  - name: a
    image: busybox:1.36.1
    command: ["sleep", "600"]
  - name: b
    image: busybox:1.36.1
    command: ["sleep", "600"]
EOF
for c in "$O" "$N"; do
  f="pod-level-${c#kind-}.log"
  { "bin/kubectl-$NEW" --context "$c" apply -f "$OUT/pod-level.yaml"; "bin/kubectl-$NEW" --context "$c" wait --for=condition=Ready pod/pod-level --timeout=90s; } > "$OUT/$f" 2>&1; rc=$?
  kept=$("bin/kubectl-$NEW" --context "$c" get pod pod-level -o jsonpath='{.spec.resources.limits.memory}' 2>/dev/null)
  qos=$("bin/kubectl-$NEW" --context "$c" get pod pod-level -o jsonpath='{.status.qosClass}' 2>/dev/null)
  row "pod-level-resources" "${c#kind-}" "rc=$rc" "spec.resources.limits.memory=${kept:-dropped} qos=${qos:-none}" "$f"
done

# ---- check 7: a feature gate that 1.38 no longer knows, set the way kind sets gates --------------------------------------
say "check 7: setting a gate that exists in $OLD but not in $NEW"
GATE=$(head -1 "$OUT/gates-removed-apiserver.txt")
[ -n "$GATE" ] || GATE=$(head -1 "$OUT/gates-removed-kubelet.txt")
drop k137; drop "$NEWCL"
if [ -n "$GATE" ]; then
  VAL=$(awk -F'\t' -v g="$GATE" '$1==g{print ($3=="1"?"true":"false"); exit}' "$OUT/old-apiserver-gates.tsv" "$OUT/old-kubelet-gates.tsv")
  echo "gate picked: $GATE=$VAL (its value on $OLD, so 1.37 behaves exactly as before)"
  extra137=""; extra138=""
  [ "$NEWCL" = k138c ] && extra138="  LegacyCgroupDriverFallback: true"
  for pair in "g137:$OLD" "g138:$NEW"; do
    IFS=: read -r name v <<<"$pair"
    cfg="$OUT/kind-gate-$name.yaml"
    {
      echo "kind: Cluster"; echo "apiVersion: kind.x-k8s.io/v1alpha4"
      if [ "$name" = g138 ] && [ "$NEWCL" = k138b ]; then sed -n '/^kubeadmConfigPatchesJSON6902:/,/path: \/cgroupDriver/p' "$OUT/kind-no-cgroupdriver.yaml"; fi
      echo "featureGates:"; echo "  $GATE: $VAL"
      [ "$name" = g138 ] && [ -n "$extra138" ] && echo "$extra138"
      echo "nodes:"; echo "- role: control-plane"
    } > "$cfg"
    echo "--- $cfg"; cat "$cfg"
    mkcluster "$name" "$v" "$cfg"
    grep -iE "unrecognized feature gate|$GATE" "$OUT/create-$name.log" "$OUT/kubelet-$name.log" | head -3
    docker exec "$name-control-plane" sh -c 'crictl ps -a 2>/dev/null | head -20' > "$OUT/containers-$name.txt" 2>&1
    docker exec "$name-control-plane" sh -c 'for c in $(crictl ps -a -q --name kube-apiserver 2>/dev/null | head -1); do crictl logs --tail 20 $c; done' > "$OUT/apiserver-$name.log" 2>&1
    drop "$name"
  done
else
  row "gate-removed-start" "$NEW" skipped "no gate removed between versions" "-"
fi

say "done in $(el)"
echo; column -t -s $'\t' "$OUT/results.tsv" || cat "$OUT/results.tsv"
