#!/usr/bin/env bash
# Short excerpts of both runs for readers and reviewers: evidence/key-excerpts-check.log, run1-check.log, run2-check.log.
set -euo pipefail
cd "$(dirname "$0")/evidence"
short() { sed -E 's#https://10.43.0.1:443/static/charts/##; s#--labels helmcharts.helm.cattle.io/configHash=[0-9A-F]+ ##; s# --values /config/.*# --values <values>#'; }
{
  echo "Source: $(cat ci.txt)"
  grep -h "^k3s version" run1/run.log
  for r in 1 2; do
    echo; echo "== run $r: every row of results.tsv (loop_revs = new Helm revisions in loop_secs seconds)"; cat run$r/results.tsv
    echo "-- before the upgrade, state.db and its WAL in KB: $(cat run$r/1-db.txt)"
    echo "-- the loop on v1.37.3, every 30 s"; cat run$r/2-loop.tsv
    cat run$r/2-summary.txt run$r/config-retry-cpu.txt
    echo "-- state.db and WAL in KB after config-retry, then after a restart: $(tr '\n' ';' < run$r/config-retry-db.txt)"
    echo "-- the app's answers while config-no-policy uninstalled and reinstalled the chart: $(tr '\n' ';' < run$r/config-no-policy-http.txt)"
    echo "-- experimental CRDs on the fresh cluster: docs config: $(cat run$r/fresh-docs-config-crds.txt); with the two lines: $(cat run$r/fresh-docs-config-fixed-crds.txt)"
    [ ! -f run$r/stalls.txt ] || { echo "-- copies whose helm job was stuck after a start"; cat run$r/stalls.txt; }
  done
} > key-excerpts-check.log
for r in 1 2; do {
  echo "== run $r: packaged manifest"; cat run$r/2-packaged-manifest.yaml
  echo "== releases kept while looping"; tr '\n' ' ' < run$r/2-releases.txt; echo
  for f in 2 patch skip-only skip-and-patch config-retry config-removed config-no-policy disable fixed fresh fresh-docs-config fresh-docs-config-fixed; do echo "== helm pods: $f"; short < run$r/$f-job.log | tail -14; done
  echo "== kubectl -n kube-system get helmchartconfig gateway-api-crd -o jsonpath='{.spec}' after applying config-retry, config-no-policy and the docs config"; grep -h '^{"fail' run$r/run.log
  echo "== config-no-policy: the CRDs, their keep annotation and creation time"; cat run$r/config-no-policy-crds.tsv; cat run$r/config-no-policy-objects.txt
} > run$r-check.log; done
wc -c ./*.log
