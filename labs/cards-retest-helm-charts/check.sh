#!/usr/bin/env bash
# Same-day retest of the Helm chart answers on the Ready-to-post page: today's newest chart versions on today's newest Helm.
# For each chart: does the released chart still fail, does helm-schema-refs.py still fix it, is the manifest the same as the
# released chart on Helm 4.3.2, and is a wrong value still refused? Renders only, installs nothing. Needs curl and python3.
set -uo pipefail
cd "$(dirname "$0")"; OUT=${OUT:-evidence/local}; mkdir -p "$OUT" bin work; rm -rf work/*
get() { [ -x "bin/$1" ] || { curl -fsSL --retry 3 "https://get.helm.sh/helm-$1-linux-amd64.tar.gz" | tar -xz -C work && mv work/linux-amd64/helm "bin/$1"; }; }
NEW=$(curl -fsSL -o /dev/null -w '%{url_effective}' https://github.com/helm/helm/releases/latest | sed 's#.*/##')
get v4.3.2; get v4.3.3; get "$NEW"; echo "date $(date -u +%F' '%T) UTC, newest Helm $NEW, $(python3 --version)" | tee "$OUT/versions.txt"
h() { local v=$1; shift; "bin/$v" "$@"; }
h v4.3.3 pull oci://ghcr.io/immich-app/immich-charts/immich --untar -d work/released >/dev/null 2>&1
h v4.3.3 pull authelia --repo https://charts.authelia.com --untar -d work/released
for c in dagster-user-deployments dagster; do h v4.3.3 pull $c --repo https://dagster-io.github.io/helm --untar -d work/released; done
norm() { sed -E 's/^( *[a-z_.]*\.key: ).*/\1RANDOM/; s/^( *authelia.com\/checksum-secret: ).*/\1RANDOM/' "$1"; }
declare -A OK=([immich]="--set immich.persistence.library.existingClaim=library" [authelia]="" [dagster-user-deployments]="" [dagster]="")
declare -A BAD=([immich]="server.controllers.main.replicaz=2" [authelia]="pod.autoscaling.behavior=fast" [dagster-user-deployments]="imagePullSecrets[0].name=5" [dagster]="imagePullSecrets[0].name=5")
for c in dagster-user-deployments dagster immich authelia; do
  echo "== $c $(grep -m1 '^version:' work/released/$c/Chart.yaml), external refs: $(grep -rhoE '"\$ref": *"https?://[^"]+' work/released/$c --include=values.schema.json | wc -l)"
  K="--kube-version 1.34.0"
  h v4.3.2 template app work/released/$c ${OK[$c]} $K > work/$c-old.yaml 2> work/$c-old.err && echo "released on 4.3.2: renders, $(wc -l < work/$c-old.yaml) lines" || echo "released on 4.3.2: FAILS $(head -c 200 work/$c-old.err)"
  for v in v4.3.3 "$NEW"; do h $v template app work/released/$c ${OK[$c]} $K > /dev/null 2> work/e && echo "released on $v: renders" || echo "released on $v: refused, $(grep -o 'external schema.*supported' work/e | head -1)"; done
  mkdir -p work/fixed; cp -r work/released/$c work/fixed/; python3 helm-schema-refs.py inline work/fixed/$c/ | tail -3
  h "$NEW" template app work/fixed/$c ${OK[$c]} $K > work/$c-new.yaml 2> work/e && echo "fixed on $NEW: renders" || echo "fixed on $NEW: FAILS $(head -c 300 work/e)"
  diff <(norm work/$c-old.yaml) <(norm work/$c-new.yaml) > "$OUT/diff-$c.txt" && echo "fixed on $NEW = released on 4.3.2: same manifest" || echo "manifests differ, $(wc -l < "$OUT/diff-$c.txt") diff lines"
  h "$NEW" template app work/fixed/$c ${OK[$c]} $K --set "${BAD[$c]}" > /dev/null 2> work/e && echo "wrong value ${BAD[$c]}: ACCEPTED" || echo "wrong value ${BAD[$c]}: refused, $(grep -E 'got|additional|not allowed' work/e | head -1 | cut -c1-160)"
done 2>&1 | tee "$OUT/summary.txt"
echo "-- immich: the same typo with --skip-schema-validation"
I="work/released/immich ${OK[immich]} --kube-version 1.34.0 --skip-schema-validation"
h "$NEW" template app $I > work/p.yaml; h "$NEW" template app $I --set server.controllers.main.replicaz=2 > work/t.yaml
cmp -s work/p.yaml work/t.yaml && echo "typo accepted, manifest unchanged" | tee -a "$OUT/summary.txt" || echo "typo changed the manifest or failed" | tee -a "$OUT/summary.txt"
