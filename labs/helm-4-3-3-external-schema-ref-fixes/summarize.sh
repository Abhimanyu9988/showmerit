#!/usr/bin/env bash
# Writes evidence/key-excerpts-check.log (the lines the README and article quote, long addresses shortened) from both
# runs, and copies each run.log to evidence/runN-check.log. Run after evidence/run1 and evidence/run2 are in place.
set -uo pipefail
export LC_ALL=C
cd "$(dirname "$0")/evidence"
for n in 1 2; do cp "run$n/run.log" "run$n-check.log"; done
short() { sed -E 's#https://raw.githubusercontent.com/Abhimanyu9988/showmerit/[0-9a-f]+/labs/[a-z0-9-]+/shared/app-values.json#<shared schema>#g; s#https://raw.githubusercontent.com/bjw-s-labs/[a-z0-9./-]+values.schema.json#<bjw-s common 5.2.1 schema>#g; s#https://raw.githubusercontent.com/yannh/[a-zA-Z0-9./_-]+_definitions.json#<yannh k8s 1.19 definitions>#g'; }
block() {
  r=$1
  sed -n '/^== versions/,/^$/p' $r/run.log | grep -v started
  echo "== A. one small chart: helm, schema, values, exit, last line (rows with the skip flag all exit 0 and render verbos: $(awk -F'\t' '$3=="typo+skip" && $4==0 && /verbos/' $r/a-cases.tsv | wc -l) of $(grep -c 'typo+skip' $r/a-cases.tsv))"
  grep -v 'typo+skip' $r/a-cases.tsv | awk -F'\t' 'NR==1 || $1=="v4.3.2" || $1=="v4.3.3"'
  echo "-- 3.22.1 gives the same exit codes as 4.3.2, and 3.22.2 the same as 4.3.3:"
  for p in "v3.22.1 v4.3.2" "v3.22.2 v4.3.3"; do read -r a b <<< "$p"; diff <(awk -F'\t' -v v=$a '$1==v{print $2,$3,$4}' $r/a-cases.tsv) <(awk -F'\t' -v v=$b '$1==v{print $2,$3,$4}' $r/a-cases.tsv) >/dev/null && echo "   $a = $b: yes" || echo "   $a = $b: NO"; done
  grep -E '^   v[0-9.]+ lint exit' $r/run.log | cut -c1-110
  echo "-- helm-schema-refs.py on the sibling file and on a packed subchart"; sed -n '/^-- helm-schema-refs.py on the file/,/^$/p' $r/run.log | sed 1d
  echo "== B. published charts"; grep -E '^   (\$ helm pull|.* is rendered with)' $r/run.log
  sed -n '/^-- helm-schema-refs.py list/,/^immich/p' $r/run.log | grep -v '^immich' | grep -vE '^      (1|7|18) external'
  echo "-- chart, copy, helm, values, exit, lines, last line (Helm 4; Helm 3 gives the same exit codes)"
  awk -F'\t' 'NR==1 || $3 ~ /^v4/' $r/b-cases.tsv
  echo "-- Helm 3 exit codes the same as Helm 4: $(diff <(awk -F'\t' '$3=="v3.22.1"||$3=="v3.22.2"{print $1,$2,$4,$5}' $r/b-cases.tsv) <(awk -F'\t' '$3=="v4.3.2"||$3=="v4.3.3"{print $1,$2,$4,$5}' $r/b-cases.tsv) >/dev/null && echo yes || echo NO)"
  sed -n '/^-- same manifests/,/^-- seconds/p' $r/run.log | cut -c1-230
  cat $r/b-seconds.tsv
  echo "== C. Argo CD: step, app, sync, health, LOG_LEVEL in the cluster, ready pods, condition"
  grep '^   Argo CD image' $r/run.log
  cut -f1-7 $r/c-apps.tsv
  tail -1 $r/run.log
}
block run1 | short > /tmp/b1.$$; block run2 | short > /tmp/b2.$$
{
  cat /tmp/b1.$$
  echo; echo "################ run 2 against run 1 (seconds left out)"
  norm() { grep -vE '^(immich|authelia|dagster-user-deployments)	v[0-9.]+	(released|fixed)	[0-9]|PASSED in' "$1"; }
  if diff <(norm /tmp/b1.$$) <(norm /tmp/b2.$$) > /tmp/d.$$; then echo "every line above is the same in run 2"; else echo "these lines differ:"; cat /tmp/d.$$; fi
  echo "run 2 seconds:"; cat run2/b-seconds.tsv; tail -1 run2/run.log
} > key-excerpts-check.log
rm -f /tmp/b1.$$ /tmp/b2.$$ /tmp/d.$$
echo "wrote evidence/key-excerpts-check.log ($(wc -c < key-excerpts-check.log) bytes)"
