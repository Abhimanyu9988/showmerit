#!/usr/bin/env bash
# Does the immich chart 0.14.0 render on Helm 4.3.3 and 3.22.2 again, with the value checks on, and what else changes
# with it? Renders only, installs nothing. Needs curl, python3, sudo unshare (Linux amd64).
set -uo pipefail
cd "$(dirname "$0")"; OUT=${OUT:-evidence/local}; rm -rf "$OUT" work; mkdir -p "$OUT" work bin
R=$OUT/results.tsv; printf 'chart\thelm\tcase\texit\tresult\n' >"$R"
for v in v4.3.2 v4.3.3 v3.22.2; do curl -fsSL --retry 3 "https://get.helm.sh/helm-$v-linux-amd64.tar.gz" | tar -xz -C work && mv work/linux-amd64/helm bin/$v; done
{ date -u +'%F %T UTC'; for v in v4.3.2 v4.3.3 v3.22.2; do bin/$v version --short; done; python3 --version; } | tee "$OUT/versions.txt"
for c in 0.13.4 0.14.0; do mkdir -p work/$c; bin/v4.3.3 pull oci://ghcr.io/immich-app/immich-charts/immich --version $c -d work/$c 2>&1 | grep -i digest | sed "s/^/$c /" | tee -a "$OUT/versions.txt"; tar -xzf work/$c/immich-$c.tgz -C work/$c; done
PVC="--set immich.persistence.library.existingClaim=library"
t() { # chart helm case args...
  local c=$1 v=$2 n=$3; shift 3; local pre=(); [ "$n" = no-network ] && pre=(sudo unshare -n)
  "${pre[@]}" bin/$v template immich work/$c/immich $PVC "$@" >"work/$c-$v-$n.yaml" 2>"work/$c-$v-$n.err"; local x=$?
  local m="renders, $(wc -l <"work/$c-$v-$n.yaml") lines"; [ $x = 0 ] || m=$(grep -E "external schema|false schema|got |additional|not allowed|no such|dial" "work/$c-$v-$n.err" | tail -1 | sed 's/^ *//' | cut -c1-220); [ -n "$m" ] || m=$(tail -1 "work/$c-$v-$n.err" | cut -c1-220)
  printf '%s\t%s\t%s\t%s\t%s\n' "$c" "$v" "$n" "$x" "$m" | tee -a "$R"; }
for c in 0.13.4 0.14.0; do for v in v4.3.2 v4.3.3 v3.22.2; do
  t $c $v as-released; t $c $v no-network; t $c $v typo --set server.controllers.main.replicaz=2; t $c $v typo-with-skip --set server.controllers.main.replicaz=2 --skip-schema-validation
done; done
for c in 0.13.4 0.14.0; do python3 helm-schema-refs.py list work/$c/immich-$c.tgz >"work/list-$c.txt" 2>&1; x=$?; printf '%s\tour script\tlist\t%s\t%s\n' "$c" "$x" "$(tail -1 "work/list-$c.txt" | cut -c1-220)" | tee -a "$R"; done
for c in 0.13.4 0.14.0; do echo "== $c, default values"; grep -hoE 'image: .*' "work/$c-v4.3.2-as-released.yaml" | sort -u; grep -hE 'name: IMMICH_' "work/$c-v4.3.2-as-released.yaml" | sort -u; done | sed 's/^ *//' | tee "$OUT/images.txt"
echo "== 0.14.0 with the Immich version of 0.13.4" | tee -a "$OUT/images.txt"
bin/v4.3.3 template immich work/0.14.0/immich $PVC --set controllers.main.containers.main.image.tag=v3.2.0 2>&1 | grep -hoE 'image: .*|^Error.*' | sort -u | tee -a "$OUT/images.txt"
