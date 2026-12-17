#!/usr/bin/env bash
# xpumd 2.4.0 as released, with its external definitions copied in, and with the external $refs removed.
set -uo pipefail
export LC_ALL=C
OUT=${OUT:-evidence/local}
CHART=oci://ghcr.io/intel/xpumanager/charts/xpumd
VERSION=2.4.0
KUBE=1.34.0
HELMS=(v4.3.2 v4.3.3 v3.22.1 v3.22.2)
mkdir -p "$OUT" bin
OUT=$(cd "$OUT" && pwd)
rm -rf work; mkdir -p work
exec > >(tee "$OUT/run.log") 2>&1
BAD=0
fail() { echo "CHECK FAILED: $*"; BAD=1; }

for v in "${HELMS[@]}"; do
  [ -x "bin/helm-$v" ] && continue
  curl -fsSL --retry 3 "https://get.helm.sh/helm-$v-linux-amd64.tar.gz" -o "work/$v.tgz" || { echo "CHECK FAILED: no Helm $v"; exit 1; }
  want=$(curl -fsSL --retry 3 "https://get.helm.sh/helm-$v-linux-amd64.tar.gz.sha256sum" | cut -d' ' -f1)
  [ "$want" = "$(sha256sum "work/$v.tgz" | cut -d' ' -f1)" ] || { echo "CHECK FAILED: checksum of Helm $v"; exit 1; }
  tar -xzf "work/$v.tgz" -C work linux-amd64/helm && mv work/linux-amd64/helm "bin/helm-$v"
done
for v in "${HELMS[@]}"; do echo "$("bin/helm-$v" version --template '{{.Version}} ({{.GitCommit}})')"; done
python3 --version

echo "== pull"
bin/helm-v4.3.3 pull $CHART --version $VERSION -d work || { echo "CHECK FAILED: pull"; exit 1; }
sha256sum work/xpumd-$VERSION.tgz
for c in released inlined dropped; do mkdir -p work/$c; tar -xzf work/xpumd-$VERSION.tgz -C work/$c; done

echo "== list"
python3 helm-schema-refs.py list work/xpumd-$VERSION.tgz | tee "$OUT/list.txt"
echo "== inline"
python3 helm-schema-refs.py inline work/inlined/xpumd | tee "$OUT/inline.txt" || fail "inline"
echo "== remove the external \$ref lines (the issue's alternative)"
python3 - <<'PY' | tee "$OUT/dropped.txt"
import json, pathlib

def drop(x):
    n = 0
    if isinstance(x, dict):
        if isinstance(x.get("$ref"), str) and not x["$ref"].startswith("#"):
            print("  ", x["$ref"].rsplit("/", 1)[-1], "| left:", {k: v for k, v in x.items() if k in ("type", "items")})
            del x["$ref"]
            n += 1
        n += sum(drop(v) for v in x.values())
    elif isinstance(x, list):
        n += sum(drop(v) for v in x)
    return n

for p in sorted(pathlib.Path("work/dropped/xpumd").rglob("values.schema.json")):
    s = json.loads(p.read_text())
    n = drop(s)
    p.write_text(json.dumps(s, indent=2) + "\n")
    print(p, n, "removed")
PY

# default: the chart's own values. deep: a number where a toleration key must be text. shallow: text where nodeSelector must be a map.
short() { grep -v '^ *$' "$1" | tail -1 | tr '\t' ' ' | sed 's/^ *//' | cut -c1-300; }
: > "$OUT/output.txt"
printf 'helm\tchart\tvalues\texit\tlines\tlast_line\n' > "$OUT/results.tsv"
echo "== render"
for v in "${HELMS[@]}"; do for c in released inlined dropped; do for case in default deep deep+skip shallow; do
  args=()
  case $case in
    deep*) args+=(--set 'tolerations[0].key=5') ;;
    shallow) args+=(--set-string 'nodeSelector=gpu') ;;
  esac
  [[ $case == *skip ]] && args+=(--skip-schema-validation)
  o=work/$v-$c-$case
  "bin/helm-$v" template xpumd work/$c/xpumd --kube-version $KUBE "${args[@]}" > "$o.yaml" 2> "$o.err"; rc=$?
  { echo "\$ helm-$v template xpumd ($c) ${args[*]}"; echo "exit $rc"; cat "$o.err"; grep -A3 'tolerations:' "$o.yaml" | head -8; echo; } >> "$OUT/output.txt"
  printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$v" "$c" "$case" "$rc" "$(wc -l < "$o.yaml")" "$([ $rc = 0 ] || short "$o.err")" | tee -a "$OUT/results.tsv"
done; done; done

echo "== same manifest as the released chart on the old Helm?"
for p in "v4.3.2 v4.3.3" "v3.22.1 v3.22.2"; do
  read -r a b <<< "$p"
  for c in inlined dropped; do
    if [ -s "work/$a-released-default.yaml" ] && cmp -s "work/$a-released-default.yaml" "work/$b-$c-default.yaml"; then echo "$a released = $b $c"
    else echo "$a released != $b $c"; diff "work/$a-released-default.yaml" "work/$b-$c-default.yaml" | head -10; fi
  done
done | tee "$OUT/same.txt"

code() { awk -F'\t' -v h="$1" -v c="$2" -v k="$3" '$1==h && $2==c && $3==k {print $4}' "$OUT/results.tsv"; }
for v in v4.3.2 v3.22.1; do [ "$(code $v released default)" = 0 ] || fail "$v: the released chart should render"; done
for v in v4.3.3 v3.22.2; do
  [ "$(code $v released default)" != 0 ] || fail "$v: the released chart should be refused"
  [ "$(code $v inlined default)" = 0 ] || fail "$v: the inlined chart should render"
  [ "$(code $v inlined deep)" != 0 ] || fail "$v: the inlined chart should refuse the wrong value"
done
[ $BAD = 0 ] && echo "ALL CHECKS PASSED"
exit $BAD
