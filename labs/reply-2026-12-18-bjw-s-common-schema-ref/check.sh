#!/usr/bin/env bash
# bjw-s-labs/helm-charts#722: app-template, and charts of your own that depend on the `common` library, point their
# values.schema.json at a URL. Helm 4.3.3 and 3.22.2 refuse that. Does one bundled schema file fix both, and is it still strict?
# Renders only, installs nothing. Needs Linux x86-64, curl and python3 (3.12 or newer).
set -uo pipefail
cd "$(dirname "$0")"; OUT=${OUT:-evidence/local}; mkdir -p "$OUT" bin; rm -rf work; mkdir -p work/released work/fixed
TOOL=../helm-4-3-3-external-schema-ref-fixes/helm-schema-refs.py
get() { [ -x "bin/$1" ] || { curl -fsSL --retry 3 "https://get.helm.sh/helm-$1-linux-amd64.tar.gz" | tar -xz -C work && mv work/linux-amd64/helm "bin/$1"; }; }
NEW=$(curl -fsSL -o /dev/null -w '%{url_effective}' https://github.com/helm/helm/releases/latest | sed 's#.*/##')
for v in v4.3.2 v4.3.3 v3.22.2 "$NEW"; do get "$v"; done
VERS=$(printf '%s\n' v4.3.3 v3.22.2 "$NEW" | sort -uV | xargs)
bin/v4.3.3 pull oci://ghcr.io/bjw-s-labs/helm/app-template --untar -d work/released > /dev/null 2>&1
A=work/released/app-template; V=$(sed -n 's/^version: //p' $A/Chart.yaml)
echo "date $(date -u +%F' '%T) UTC, newest Helm $NEW, $(python3 --version), app-template $V" | tee "$OUT/versions.txt"

# A chart of your own that depends on `common`, with the same one-line schema as app-template
mkdir -p work/released/mychart/templates; M=work/released/mychart
cat > $M/Chart.yaml <<Y
apiVersion: v2
name: mychart
version: 0.1.0
dependencies:
  - name: common
    repository: oci://ghcr.io/bjw-s-labs/helm
    version: $V
Y
echo '{{ include "bjw-s.common.loader.all" . }}' > $M/templates/common.yaml
cp $A/values.schema.json $M/
cat > work/values.yaml <<'Y'
controllers:
  main:
    containers:
      main:
        image: {repository: docker.io/library/nginx, tag: "1.29"}
        env: {TZ: UTC}
        probes: {liveness: {enabled: true}}
service:
  main: {controller: main, ports: {http: {port: 80}}}
ingress:
  main: {hosts: [{host: app.example.com, paths: [{path: /, service: {identifier: main, port: http}}]}]}
persistence:
  data: {type: persistentVolumeClaim, accessMode: ReadWriteOnce, size: 1Gi}
Y
bin/v4.3.3 dependency build $M > /dev/null 2>&1 || echo "dependency build failed"
t() { local v=$1; shift; "bin/$v" template app "$@" -f work/values.yaml --kube-version 1.34.0; }
why() { grep -E 'external schema|got|additional|not allowed|rror' "$1" | head -1 | sed -E 's/^ *//' | cut -c1-200; }
{
echo "app-template $V schema: $(tr -d '\n ' < $A/values.schema.json)"
cp -r $A work/fixed/; python3 $TOOL inline work/fixed/app-template/ | grep -v downloading
cp -r $M work/fixed/; cp work/fixed/app-template/values.schema.json work/fixed/mychart/     # the one file, nothing else
echo "bundled file: $(wc -c < work/fixed/app-template/values.schema.json) bytes, external refs left: $(grep -cE '"\$ref": *"[^#]' work/fixed/app-template/values.schema.json)"
for c in app-template mychart; do
  echo "== $c"
  t v4.3.2 work/released/$c > work/$c-old.yaml 2> work/e && echo "released on v4.3.2: renders, $(grep -c '^kind:' work/$c-old.yaml) objects" || echo "released on v4.3.2: FAILS, $(why work/e)"
  for v in $VERS; do
    t $v work/released/$c > /dev/null 2> work/e && echo "released on $v: renders" || echo "released on $v: refused, $(grep -o 'external schema.*supported' work/e | head -1)"
    if t $v work/fixed/$c > work/$c-$v.yaml 2> work/e; then
      cmp -s work/$c-old.yaml work/$c-$v.yaml && echo "bundled on $v: renders, same manifest as released on v4.3.2" || echo "bundled on $v: renders, manifest DIFFERS"
    else echo "bundled on $v: FAILS, $(why work/e)"; fi
    for bad in controllers.main.replicaz=2 service.main.ports.http.port=eighty; do
      t $v work/fixed/$c --set "$bad" > /dev/null 2> work/e && echo "bundled on $v, $bad: ACCEPTED" || echo "bundled on $v, $bad: refused"
      [ "$v" = "$NEW" ] && { echo "--- $c $bad"; cat work/e; } >> "$OUT/refusals.txt"
    done
    t $v work/released/$c --skip-schema-validation > work/p 2>/dev/null; t $v work/released/$c --skip-schema-validation --set controllers.main.replicaz=2 > work/q 2>/dev/null
    [ -s work/p ] && cmp -s work/p work/q && echo "skip flag on $v, controllers.main.replicaz=2: accepted, manifest unchanged"
  done
done
} 2>&1 | tee "$OUT/summary.txt"
