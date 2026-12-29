#!/usr/bin/env bash
# BEFORE and the problem: Amazon Linux 2023 launched before the Dirty Wrap fix (18 Dec 2026), and dnf. README.md has the table.
#  1. Repository check: fresh containers img17-1, img17-2 (2023.12.20261217.0) and the control img19-1, img19-2 (20261219.0).
#  2. node-a, node-b on EKS AMI v20261216 (checked by AMI name): running kernel, versionlock, then four steps in node.sh, one
#     change at a time: plain and advisory with the lock on, then both again with it off. No reboot here.
#  3. node-c, a new node on the EKS image AWS recommends today: only read, nothing changed.
# Reproduced when img17 offers no fixed kernel and img19 does, both v20261216 nodes run an unfixed kernel and the locked plain
# upgrade installs none, node-c answered, and no host pod was restarted. The other steps are measured, not gated.
set -uo pipefail
cd "$(dirname "$0")"
. ./lib.sh
. ./splunk.sh
. ./node.sh

start_clock 840 not_reproduced

aws eks update-kubeconfig --name "$(terraform output -raw cluster_name)" --region "$AWS_REGION" >/dev/null || fail "could not write kubeconfig"
for v in SPLUNK_REALM SPLUNK_ACCESS_TOKEN SPLUNK_API_TOKEN; do [ -n "${!v:-}" ] || fail "$v is not set"; done

WANT=$(terraform output -raw node_total 2>/dev/null); [[ "$WANT" =~ ^[0-9]+$ ]] || WANT=2   # 3 on EKS, kind's 2 in the rehearsal
echo "== 1. Waiting for $WANT nodes"
ready=0
t0=$(date +%s)
while [ $(( $(date +%s) - t0 )) -lt 300 ]; do
  ready=$(kubectl --request-timeout=15s get nodes --no-headers 2>/dev/null | grep -c ' Ready' || true)
  [ "${ready:-0}" -ge "$WANT" ] && break
  sleep 10
done
[ "${ready:-0}" -ge "$WANT" ] || fail "nodes did not become Ready"
kubectl get nodes -o custom-columns='NAME:.metadata.name,OS:.status.nodeInfo.osImage,KERNEL:.status.nodeInfo.kernelVersion,KUBELET:.status.nodeInfo.kubeletVersion'
# node-a and node-b: the two EKS workers (in the free rehearsal, kind's two nodes, where the node steps are skipped).
kubectl get nodes -l '!node-role.kubernetes.io/control-plane' -o jsonpath='{range .items[*]}{.metadata.name}{"\n"}{end}' | head -2 > nodes.txt
[ "$(wc -l < nodes.txt)" -ge 1 ] || fail "no worker node"
AL=$(al2023_nodes)
echo "$AL" > al2023.txt
echo "nodes: $(tr '\n' ' ' < nodes.txt); every node Amazon Linux 2023: $AL"
# On EKS (aws:// provider IDs) the node steps must run: a node that isn't seen as Amazon Linux 2023 stops the run.
case "$(kubectl get nodes -o jsonpath='{.items[0].spec.providerID}')" in
  aws://*) [ "$AL" = 1 ] || fail "EKS nodes not seen as Amazon Linux 2023: $(kubectl get nodes -o jsonpath='{.items[*].status.nodeInfo.osImage}')" ;;
esac
if [ "$AL" = 1 ]; then   # node-a and node-b are the two on the pinned release; the other one runs the image AWS recommends today
  kubectl get nodes -o jsonpath='{range .items[*]}{.metadata.name}{"\n"}{end}' > all.txt; : > nodes.txt; : > new.txt
  for n in $(cat all.txt); do
    ami_of "$n" | grep -q -- "-$AMI_RELEASE" && echo "$n" >> nodes.txt || echo "$n" >> new.txt
  done
  [ "$(wc -l < nodes.txt)" = 2 ] && [ "$(wc -l < new.txt)" = 1 ] || fail "expected 2 nodes on $AMI_RELEASE and 1 on the recommended image, got $(wc -l < nodes.txt) and $(wc -l < new.txt)"
fi
if [ "$AL" = 1 ]; then   # before anything else: both nodes must be on the pinned release, or the run proves nothing
  for n in $(cat nodes.txt); do
    a=$(ami_of "$n" | tr '\t' ' '); echo "$n AMI: $a"
    grep -q -- "-$AMI_RELEASE" <<<"$a" || fail "$n is not on EKS AMI release $AMI_RELEASE: ${a:-unknown}"
  done
fi

echo "== 2. Splunk OTel Collector chart 0.165.0 (host metrics every 10 s, values.yaml) and the host and repo pods"
for i in 1 2 3; do
  helm repo add splunk-otel-collector-chart https://signalfx.github.io/splunk-otel-collector-chart >/dev/null 2>&1 && helm repo update >/dev/null 2>&1 && break
  sleep 10
done
helm upgrade --install splunk-otel-collector splunk-otel-collector-chart/splunk-otel-collector --version 0.165.0 \
  --namespace splunk --create-namespace \
  --set splunkObservability.realm="$SPLUNK_REALM" --set splunkObservability.accessToken="$SPLUNK_ACCESS_TOKEN" \
  --set clusterName="$LAB_NAME" --set cloudProvider=aws --set distribution=eks -f values.yaml >/dev/null || fail "collector install failed"
kubectl apply -f k8s/10-host.yaml >/dev/null || fail "could not apply k8s/10-host.yaml"
host_ready "$(cap 150 600)"
kubectl -n splunk rollout status daemonset/splunk-otel-collector-agent --timeout="$(cap 150 560)s" >/dev/null || { why_agent; fail "collector agent not ready"; }
echo "chart $(helm -n splunk list -o json | jq -r '.[0].chart'): agent $(kubectl -n splunk get daemonset splunk-otel-collector-agent -o jsonpath='{.spec.template.spec.containers[0].image}') ready on $(kubectl -n splunk get daemonset splunk-otel-collector-agent -o jsonpath='{.status.numberReady}') nodes"

# The Splunk point counts rest on 10 s host metrics: read it from the config the agent really got, and stop if it isn't 10s.
kubectl -n splunk get configmap splunk-otel-collector-otel-agent -o jsonpath='{.data.relay}' > agent-relay.yaml || fail "could not read the agent's config"
hm=$(interval_of agent-relay.yaml host_metrics); used=$(grep -cE '^ *- host_metrics$' agent-relay.yaml)
echo "agent config: host_metrics collection_interval ${hm:-none}, listed in $used pipeline(s)"
measure agent_host_metrics_interval_s agent "$(seconds_of "${hm:-0}")"
[ "$hm" = 10s ] && [ "$used" -ge 1 ] || fail "the agent's host_metrics interval is '${hm:-none}' in $used pipeline(s), not 10s"

echo "== 3. Standard AL2023: the newest kernel6.12 in each image's own repository version (plain dnf upgrade)"
repo_runs own "$(cap 240 420)" img17-1 img17-2 img19-1 img19-2 &
repo_job=$!

echo "== 4. EKS AL2023 nodes: running kernel, versionlock, plain dnf upgrade, AWS's advisory command"
if [ "$AL" = 1 ]; then
  rec=$(aws ssm get-parameter --name /aws/service/eks/optimized-ami/1.34/amazon-linux-2023/x86_64/standard/recommended/image_id --query Parameter.Value --output text 2>/dev/null)
  ami_name "$rec" | tr '\t' ' ' > recommended.txt
  echo "recommended EKS 1.34 AL2023 AMI today: $(cat recommended.txt)"
  i=0
  while read -r n; do
    i=$((i + 1)); l=node-$( [ "$i" = 1 ] && echo a || echo b ); echo "$n" > "name-$l.txt"
    node_before "$l" "$n" &
  done < nodes.txt
  wait $(jobs -p | grep -v "^$repo_job$") 2>/dev/null
else
  echo "node steps skipped: the nodes run $(kubectl get nodes -o jsonpath='{.items[0].status.nodeInfo.osImage}'), not Amazon Linux 2023 (the free rehearsal on kind; the paid lab runs them on EKS)"
fi
wait "$repo_job" || echo "the repository queries had a problem (above)"

echo "== 5. Results"
ok=1
for r in img17-1 img17-2 img19-1 img19-2; do
  v=$(repo_field "own-$r" newest); f=$(is_fixed kernel6.12 "${v#kernel6.12-}")
  echo "$r \$ $(repo_field "own-$r" command): $v"
  measure image_newest_kernel_fixed "$r" "$f"
  case "$r" in img17-*) [ "$f" = 0 ] || ok=0 ;; img19-*) [ "$f" = 1 ] || ok=0 ;; esac
  [ -n "$v" ] && [ "$v" != none ] || ok=0
done
if [ "$AL" = 1 ]; then
  for l in node-a node-b; do
    [ -s "node-$l.txt" ] || { echo "$l: no output"; ok=0; continue; }
    grep -v '^STATE' "node-$l.txt"
    pkg=$(state "$l" pkg); run=$(state "$l" run)
    [ -n "$pkg" ] && [ -n "$(fixed_of "$pkg")" ] || { echo "$l: unknown kernel package '$pkg'"; ok=0; continue; }
    echo "$l: running $run; newest $pkg installed: plain $(state "$l" plain), advisory $(state "$l" advisory), unlocked-plain $(state "$l" unlocked_plain), unlocked-advisory $(state "$l" unlocked_advisory)"
    measure node_kernel_locked "$l" "$( [ "$(state "$l" locked)" -gt 0 ] 2>/dev/null && echo 1 || echo 0)"
    measure node_running_fixed_before "$l" "$(is_fixed "$pkg" "$run")"
    for k in plain advisory unlocked_plain unlocked_advisory; do
      measure node_installed_fixed "$l-${k//_/-}" "$(is_fixed "$pkg" "$(state "$l" "$k")")"
    done
    [ "$(is_fixed "$pkg" "$run")" = 0 ] && [ -n "$(state "$l" plain)" ] && [ "$(is_fixed "$pkg" "$(state "$l" plain)")" = 0 ] || ok=0
  done
  rec_al2023_version "$(cat recommended.txt)"
  c=$(cat new.txt); run=$(hx "$c" 20 uname -r); pkg=$(hx "$c" 20 rpm -qf "/boot/vmlinuz-$run" --qf '%{NAME}\n' | head -1)
  echo "node-c ($c), a new node on the recommended image, no dnf and no extra reboot: AMI $(ami_of "$c" | tr '\t' ' ')"
  echo "node-c: $(hx "$c" 20 rpm -q system-release); uname -r $run; $pkg lines in dnf versionlock list: $(hx "$c" 90 dnf -q versionlock list 2>/dev/null | grep -c "^$pkg-[0-9]")"
  measure new_node_running_fixed node-c "$(is_fixed "$pkg" "$run")"
  [ -n "$run" ] || ok=0
  echo "host pods: $(host_restarts | tr '\n' ';')"
  host_restarts | grep -qv ' restarts=0 ' && { echo "a host pod was restarted during the node steps, so they don't count"; ok=0; }
fi
[ "$ok" = 1 ] && emit reproduced || emit not_reproduced
