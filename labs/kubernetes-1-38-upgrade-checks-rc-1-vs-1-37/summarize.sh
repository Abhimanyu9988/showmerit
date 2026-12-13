#!/usr/bin/env bash
# Writes evidence/key-excerpts-check.log from both runs' raw files (the lines the article quotes), and copies each
# run's run.log to evidence/runN-check.log. Run after both runs' evidence is in evidence/run1 and evidence/run2.
set -uo pipefail
export LC_ALL=C
cd "$(dirname "$0")/evidence"
for n in 1 2; do cp "run$n/run.log" "run$n-check.log"; done
block() {
  r=$1
  echo "== versions"; cat $r/versions.txt; grep -h containerd $r/containerd-k138.txt
  echo "== cluster creation (kind defaults, then one leftover gate)"; grep -E '^(create|server)' $r/results.tsv | cut -f1-4
  echo "== kubelet config on the 1.38.0-rc.1 node, and what the kubelet did with it"
  grep -E '^cgroupDriver' $r/kubelet-config-k138.yaml; grep -m1 'cgroup driver setting received from the CRI runtime' $r/kubelet-k138.log | sed 's/.*\] //'
  echo "== feature gates reported by kube-apiserver /metrics (kubernetes_feature_enabled)"; grep -E '^gates:' $r/results.tsv | cut -f1-4
  echo "-- removed in 1.38.0-rc.1, with their stage and value on 1.37.4:"
  awk -F'\t' 'NR==FNR{x[$1];next} ($1 in x){printf "  %s\t%s\tenabled=%s\n",$1,($2==""?"GA":$2),$3}' $r/gates-removed-apiserver.txt $r/old-apiserver-gates.tsv
  echo "-- stage per removed gate, counted:"; awk -F'\t' 'NR==FNR{x[$1];next} ($1 in x){s[($2==""?"GA":$2)]++} END{for(k in s)print "  "k, s[k]}' $r/gates-removed-apiserver.txt $r/old-apiserver-gates.tsv | sort
  echo "-- kubelet list removed (same as apiserver?):"; diff -q $r/gates-removed-apiserver.txt $r/gates-removed-kubelet.txt >/dev/null && echo "  identical" || echo "  differs"
  echo "-- moved to GA in 1.38.0-rc.1:"; grep -- '-> GA' $r/gates-stage-changed-apiserver.tsv | cut -f1 | tr '\n' ' '; echo
  grep -E '^gate:' $r/results.tsv | cut -f1-3
  echo "== leftover gate: kind config and the kubelet's answer on 1.38.0-rc.1"; cat $r/kind-gate-g138.yaml
  grep -m2 'unrecognized feature gate' $r/kubelet-g138.log | sed -E 's/^.*kubelet\[[0-9]+\]: //'
  echo "kubelet restarts with that panic: $(grep -c 'unrecognized feature gate' $r/kubelet-g138.log) (last 400 journal lines)"
  echo "same gate on 1.37.4: $(grep -E '^create:g137' $r/results.tsv | cut -f3,4)"
  echo "== kubectl exec / port-forward, which header the client sent"; grep -E '^(exec|port-forward)' $r/results.tsv | cut -f1-4
  for f in exec-kubectl-v1.37.4-on-kind-k138-ws-false.log exec-kubectl-v1.38.0-rc.1-on-kind-k138-ws-false.log; do echo "  $f: $(grep -m1 -oE 'Sec-Websocket-Protocol: [^"]+|X-Stream-Protocol-Version: [^"]+' $r/$f)"; done
  echo "== kuberc"; grep -E '^kuberc' $r/results.tsv | cut -f1-3
  for f in $r/kuberc-v1-*-kubectl-*.log; do echo "  $(basename $f): $(head -c 400 $f | sed -E 's#/home/runner[^ ]*/##g' | tr '\n' ' ')"; done
  echo "== webhook rule naming subjectaccessreviews"; grep -E '^webhook' $r/results.tsv | cut -f1-4
  echo "== pod-level resources"; grep -E '^pod-level' $r/results.tsv | cut -f1-4
  echo "-- the Pod applied on both clusters ($r/pod-level.yaml):"; sed 's/^/  /' $r/pod-level.yaml
}
block run1 > /tmp/b1.$$; block run2 > /tmp/b2.$$
{
  echo "################ run1 (run2 below shows only lines that differ; timings and paths stripped)"
  cat /tmp/b1.$$
  echo; echo "################ run2 vs run1"
  norm() { sed -E 's/[0-9]+s(,|;)/Ns\1/g; s/run[12]//g' "$1"; }
  if diff <(norm /tmp/b1.$$) <(norm /tmp/b2.$$) > /tmp/d.$$; then echo "run2: every line above is the same in run2."; else echo "run2 differs from run1 on these lines:"; cat /tmp/d.$$; fi
} > key-excerpts-check.log
rm -f /tmp/b1.$$ /tmp/b2.$$ /tmp/d.$$
echo "wrote evidence/key-excerpts-check.log ($(wc -c < key-excerpts-check.log) bytes)"
