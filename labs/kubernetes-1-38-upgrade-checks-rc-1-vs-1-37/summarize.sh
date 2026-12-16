#!/usr/bin/env bash
# Writes the lines the article quotes, from both runs' raw files.
#   bash summarize.sh               1.38.0 final: evidence/v1.38.0/run1 and run2 -> evidence/final-key-excerpts-check.log
#   bash summarize.sh v1.38.0-rc.1  the release candidate: evidence/run1 and run2 -> evidence/key-excerpts-check.log,
#                                   and each run's run.log -> evidence/runN-check.log
set -uo pipefail
export LC_ALL=C
cd "$(dirname "$0")/evidence"
V=${1:-v1.38.0}; N=${V#v}
if [ "$V" = v1.38.0-rc.1 ]; then A=run1 B=run2 DEST=key-excerpts-check.log; for n in 1 2; do cp "run$n/run.log" "run$n-check.log"; done
else A=$V/run1 B=$V/run2 DEST=final-key-excerpts-check.log; fi
block() {
  r=$1
  echo "== versions"; cat $r/versions.txt; grep -h containerd $r/containerd-k138.txt
  if grep -q '^sha256' $r/results.tsv; then echo "== binaries against the checksums on dl.k8s.io"; grep '^sha256' $r/results.tsv | cut -f1-3; fi
  echo "== cluster creation (kind defaults, then one leftover gate)"; grep -E '^(create|server)' $r/results.tsv | cut -f1-4
  echo "== kubelet config on the $N node, and what the kubelet did with it"
  grep -E '^cgroupDriver' $r/kubelet-config-k138.yaml; grep -hm1 'cgroup driver setting received from the CRI runtime' $r/run.log | sed 's/.*\] //'
  echo "== feature gates reported by kube-apiserver /metrics (kubernetes_feature_enabled)"; grep -E '^gates:' $r/results.tsv | cut -f1-4
  echo "-- removed in $N, with their stage and value on 1.37.4:"
  awk -F'\t' 'NR==FNR{x[$1];next} ($1 in x){printf "  %s\t%s\tenabled=%s\n",$1,($2==""?"GA":$2),$3}' $r/gates-removed-apiserver.txt $r/old-apiserver-gates.tsv
  echo "-- stage per removed gate, counted:"; awk -F'\t' 'NR==FNR{x[$1];next} ($1 in x){s[($2==""?"GA":$2)]++} END{for(k in s)print "  "k, s[k]}' $r/gates-removed-apiserver.txt $r/old-apiserver-gates.tsv | sort
  echo "-- kubelet list removed (same as apiserver?):"; diff -q $r/gates-removed-apiserver.txt $r/gates-removed-kubelet.txt >/dev/null && echo "  identical" || echo "  differs"
  echo "-- moved to GA in $N:"; grep -- '-> GA' $r/gates-stage-changed-apiserver.tsv | cut -f1 | tr '\n' ' '; echo
  grep -E '^gate:' $r/results.tsv | cut -f1-3
  echo "== leftover gate: kind config and the kubelet's answer on $N"; cat $r/kind-gate-g138.yaml
  grep -m2 'unrecognized feature gate' $r/kubelet-g138.log | sed -E 's/^.*kubelet\[[0-9]+\]: //'
  echo "kubelet restarts with that panic: $(grep -c 'unrecognized feature gate' $r/kubelet-g138.log) (in the saved part of the journal)"
  echo "same gate on 1.37.4: $(grep -E '^create:g137' $r/results.tsv | cut -f3,4)"
  echo "== kubectl exec / port-forward, which header the client sent"; grep -E '^(exec|port-forward)' $r/results.tsv | cut -f1-4
  for f in exec-kubectl-v1.37.4-on-kind-k138-ws-false.log exec-kubectl-$V-on-kind-k138-ws-false.log; do echo "  $f: $(grep -m1 -oE 'Sec-Websocket-Protocol: [^"]+|X-Stream-Protocol-Version: [^"]+' $r/$f)"; done
  echo "== kuberc"; grep -E '^kuberc' $r/results.tsv | cut -f1-3
  for f in $r/kuberc-v1-*-kubectl-*.log; do echo "  $(basename $f): $(head -c 400 $f | sed -E 's#/home/runner[^ ]*/##g' | tr '\n' ' ')"; done
  echo "== webhook rule naming subjectaccessreviews"; grep -E '^webhook' $r/results.tsv | cut -f1-4
  echo "== pod-level resources"; grep -E '^pod-level' $r/results.tsv | cut -f1-4
  echo "-- the Pod applied on both clusters ($r/pod-level.yaml):"; sed 's/^/  /' $r/pod-level.yaml
}
block "$A" > /tmp/b1.$$; block "$B" > /tmp/b2.$$
{
  echo "################ run1 (run2 below shows only lines that differ; timings and paths stripped)"
  cat /tmp/b1.$$
  echo; echo "################ cluster creation times, each run (k = kind defaults, g = one leftover gate)"
  for r in "$A" "$B"; do echo "$(basename "$r"): $(grep -E '^create:' $r/results.tsv | awk -F'\t' '{split($4,t,/[,;]/); printf "%s %s %s %s; ",$1,$2,$3,t[1]}')$(grep -oE 'done in [0-9]+s' $r/run.log | tail -1)"; done
  echo; echo "################ run2 vs run1"
  norm() { sed -E 's/[0-9]+s(,|;)/Ns\1/g; s/run[12]//g' "$1"; }
  if diff <(norm /tmp/b1.$$) <(norm /tmp/b2.$$) > /tmp/d.$$; then echo "run2: every line above is the same in run2."; else echo "run2 differs from run1 on these lines:"; cat /tmp/d.$$; fi
} > "$DEST"
rm -f /tmp/b1.$$ /tmp/b2.$$ /tmp/d.$$
echo "wrote evidence/$DEST ($(wc -c < "$DEST") bytes)"
