#!/usr/bin/env bash
# bjw-s-labs/helm-charts#722: a chart of your own that depends on the `common` library and copied app-template's one-line
# values.schema.json ("$ref" to a URL) stops on Helm 4.3.3 and 3.22.2. The published `common` PACKAGE already has the whole schema in
# one file, and so does app-template's. Does that file fix such a chart, with the same manifest, and does it still refuse a wrong value?
# Renders only, installs nothing. Needs Linux x86-64, curl and python3.
set -uo pipefail
cd "$(dirname "$0")"; OUT=${OUT:-evidence/local}; mkdir -p "$OUT" bin; rm -rf work; mkdir -p work/released work/fixed work/pkg
RAW=https://raw.githubusercontent.com/bjw-s-labs/helm-charts
get() { [ -x "bin/$1" ] || { curl -fsSL --retry 3 "https://get.helm.sh/helm-$1-linux-amd64.tar.gz" | tar -xz -C work && mv work/linux-amd64/helm "bin/$1"; }; }
NEW=$(curl -fsSL -o /dev/null -w '%{url_effective}' https://github.com/helm/helm/releases/latest | sed 's#.*/##')
for v in v4.3.2 v4.3.3 v3.22.1 v3.22.2 "$NEW"; do get "$v"; done
external() { python3 -c '
import json, sys
d = json.load(open(sys.argv[1])); own = d.get("$id", "").split("#")[0]; n = 0
def walk(x):
    global n
    if isinstance(x, list): [walk(i) for i in x]
    elif isinstance(x, dict):
        r = x.get("$ref")
        n += isinstance(r, str) and not r.startswith("#") and r.split("#")[0] != own
        [walk(i) for i in x.values()]
walk(d); print(n)' "$1"; }
: > "$OUT/packages.txt"
for c in app-template common; do for v in "" 5.3.0 5.2.1 5.2.0 5.1.0 5.0.0 4.6.2; do
  d=work/pkg/$c-${v:-newest}; mkdir -p $d
  bin/v4.3.3 pull oci://ghcr.io/bjw-s-labs/helm/$c ${v:+--version $v} --untar -d $d > /dev/null 2>&1 || { echo "$c $v: no such package" >> "$OUT/packages.txt"; continue; }
  f=$d/$c/values.schema.json
  [ -f $f ] && echo "$c $(sed -n 's/^version: //p' $d/$c/Chart.yaml): schema $(wc -c < $f) bytes, external refs $(external $f)" || echo "$c $(sed -n 's/^version: //p' $d/$c/Chart.yaml): no values.schema.json"
done; done >> "$OUT/packages.txt"
A=work/pkg/app-template-newest/app-template; V=$(sed -n 's/^version: //p' $A/Chart.yaml)
curl -fsSL "$RAW/app-template-$V/charts/other/app-template/values.schema.json" -o work/git.schema.json
echo "date $(date -u +%F' '%T) UTC, newest Helm $NEW, app-template $V" | tee "$OUT/versions.txt"; cat "$OUT/packages.txt"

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
cp work/git.schema.json $M/values.schema.json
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
echo "schema in Git, app-template-$V: $(tr -d '\n ' < work/git.schema.json)"
cp -r $M work/fixed/     # the fix: the schema file inside the `common` package that `helm dependency build` already downloaded
(cd work/fixed/mychart && ls charts
 tar -xzOf charts/common-0.0.0.tgz common/values.schema.json > new.json 2> /dev/null && mv new.json values.schema.json
 cmp -s values.schema.json ../../released/mychart/values.schema.json && echo "wrong version number in the command: values.schema.json is untouched"
 tar -xzOf charts/common-$V.tgz common/values.schema.json > new.json && mv new.json values.schema.json && echo "right version number: values.schema.json is now $(wc -c < values.schema.json) bytes")
cmp work/fixed/mychart/values.schema.json $A/values.schema.json && echo "same file in the common and app-template packages"
F=work/fixed/mychart; R=work/released/mychart
for pair in "v3.22.1 v3.22.2" "v4.3.2 v4.3.3" "v4.3.2 $NEW"; do
  set -- $pair; old=$1; new=$2
  t $old $R > work/old.yaml 2> work/e && echo "link on $old: renders, $(grep -c '^kind:' work/old.yaml) objects" || echo "link on $old: FAILS, $(why work/e)"
  t $new $R > /dev/null 2> work/e && echo "link on $new: renders" || echo "link on $new: refused, $(grep -o 'external schema.*supported' work/e | head -1)"
  t $new $F > work/new.yaml 2> work/e && { cmp -s work/old.yaml work/new.yaml && echo "package schema on $new: renders, same manifest as the link on $old" || echo "package schema on $new: renders, manifest DIFFERS"; } || echo "package schema on $new: FAILS, $(why work/e)"
  for bad in controllers.main.replicaz=2 controllers.main.type=deploymentt; do
    t $new $F --set "$bad" > /dev/null 2> work/e && echo "package schema on $new, $bad: ACCEPTED" || echo "package schema on $new, $bad: refused, $(grep "at '" work/e | head -1 | cut -c1-160)"
  done
  t $new $R --skip-schema-validation > work/p 2>/dev/null; t $new $R --skip-schema-validation --set controllers.main.replicaz=2 > work/q 2>/dev/null
  [ -s work/p ] && cmp -s work/p work/q && echo "skip flag on $new, controllers.main.replicaz=2: accepted, manifest unchanged"
done
echo "app-template package itself:"
for v in v3.22.2 "$NEW"; do t $v $A > /dev/null 2> work/e && echo "  $v: renders" || echo "  $v: FAILS, $(why work/e)"; done
} 2>&1 | tee "$OUT/summary.txt"

# A chart where this command is the wrong tool: immich links to `common` from inside its own schema
{ bin/v4.3.3 pull oci://ghcr.io/immich-app/immich-charts/immich --version 0.13.4 --untar -d work/pkg/immich > /dev/null 2>&1
python3 - work/pkg/immich/immich/values.schema.json <<'P'
import json, sys
d = json.load(open(sys.argv[1]))
def walk(x, path=""):
    if isinstance(x, dict):
        for k, v in x.items():
            if k == "$ref" and not v.startswith("#"): print(f"immich 0.13.4: external $ref at {path}")
            walk(v, f"{path}/{k}")
    elif isinstance(x, list): [walk(v, f"{path}/{i}") for i, v in enumerate(x)]
walk(d); print("immich 0.13.4: top-level keys in its schema:", ", ".join(d), "| properties:", ", ".join(d.get("properties", {})))
P
} 2>&1 | tee "$OUT/immich.txt"
