#!/usr/bin/env bash
# Two questions about our live articles, on today's versions:
# 1. The charts in our Helm 4.3.3 article: does the newest release render on 4.3.3 and 3.22.2 without our script, and since which version?
# 2. Which outside links in our live pages no longer open? One request per link.
# Renders only, installs nothing. Needs curl and python3.
set -uo pipefail
cd "$(dirname "$0")"; OUT=${OUT:-evidence/local}; mkdir -p "$OUT" bin work; rm -rf work/*
get() { [ -x "bin/$1" ] || { curl -fsSL --retry 3 "https://get.helm.sh/helm-$1-linux-amd64.tar.gz" | tar -xz -C work && mv work/linux-amd64/helm "bin/$1"; }; }
NEW=$(curl -fsSL -o /dev/null -w '%{url_effective}' https://github.com/helm/helm/releases/latest | sed 's#.*/##')
get v4.3.2; get v4.3.3; get v3.22.2; get "$NEW"
echo "date $(date -u +%F' '%T) UTC, newest Helm $NEW" | tee "$OUT/versions.txt"
H=bin/v4.3.3
$H repo add dagster https://dagster-io.github.io/helm >/dev/null; $H repo add authelia https://charts.authelia.com >/dev/null; $H repo update >/dev/null
vers() { $H search repo "$1" --versions -o json | python3 -c 'import json,sys; [print(x["version"]) for x in json.load(sys.stdin) if x["name"]==sys.argv[1]]' "$1" | head -"$2"; }
one() { # label, pull args, set args, wrong value
  local n=$1 set=$3 bad=$4 d=work/$RANDOM$RANDOM; mkdir -p $d
  $H pull $2 --untar -d $d >/dev/null 2>$d/e || { echo -e "$n\tPULL FAILED $(head -c 150 $d/e)"; return; }
  local c; c=$(ls -d $d/*/ | head -1); local line="$n\t$(grep -m1 '^version:' $c/Chart.yaml | tr -d '\r')\trefs to the outside: $(grep -rhoE '"\$ref": *"https?://[^"]+' $c --include=values.schema.json | wc -l)"
  for v in v4.3.2 v4.3.3 v3.22.2 "$NEW"; do
    if bin/$v template app $c $set --kube-version 1.34.0 >$d/$v.yaml 2>$d/e; then line+="\t$v renders"; else line+="\t$v refused ($(grep -oE 'external schema.*supported' $d/e | head -1 | cut -c1-60))"; fi; done
  if bin/v4.3.3 template app $c $set --kube-version 1.34.0 --set "$bad" >/dev/null 2>$d/e; then line+="\twrong value: ACCEPTED"; else line+="\twrong value: refused ($(grep -E 'got |not allowed|false schema|external schema' $d/e | head -1 | cut -c1-110))"; fi
  echo -e "$line"
}
{
for c in dagster-user-deployments dagster; do for v in $(vers dagster/$c 5); do one "$c" "dagster/$c --version $v" "" "imagePullSecrets[0].name=5"; done; done
for v in $(vers authelia/authelia 3); do one authelia "authelia/authelia --version $v" "" "pod.autoscaling.behavior=fast"; done
one immich "oci://ghcr.io/immich-app/immich-charts/immich" "--set immich.persistence.library.existingClaim=library" "server.controllers.main.replicaz=2"
} 2>&1 | tee "$OUT/charts.tsv"
echo "== links"
python3 links.py > work/links.tsv; echo "$(wc -l < work/links.tsv) outside links" | tee "$OUT/links-summary.txt"
while IFS=$'\t' read -r u pages; do
  code=$(curl -sSL -o /dev/null -m 25 --retry 1 -A 'Mozilla/5.0 (X11; Linux x86_64) showmerit-link-check' -w '%{http_code} %{url_effective}' "$u" 2>/dev/null)
  printf '%s\t%s\t%s\n' "$code" "$u" "$pages"; sleep 0.7
done < work/links.tsv > work/all.tsv
cut -d' ' -f1 work/all.tsv | sort | uniq -c | tee -a "$OUT/links-summary.txt"
grep -v '^200 ' work/all.tsv | tee "$OUT/links-not-200.tsv"
