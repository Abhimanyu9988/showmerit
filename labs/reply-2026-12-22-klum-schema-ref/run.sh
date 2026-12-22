#!/usr/bin/env bash
# klum chart 1.17.2 (jadolg/helm-klum at e0f33ab) as released, and with its external definitions copied in.
set -uo pipefail
export LC_ALL=C
OUT=${OUT:-evidence/local}
REPO=https://github.com/jadolg/helm-klum
COMMIT=e0f33ab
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

echo "== chart"
git clone -q "$REPO" work/src && git -C work/src checkout -q "$COMMIT" || { echo "CHECK FAILED: clone"; exit 1; }
git -C work/src log -1 --format='%H %cd %s'
grep -E '^(name|version|appVersion):' work/src/klum/Chart.yaml
sha256sum work/src/klum/values.schema.json
for c in released inlined; do mkdir -p work/$c; cp -r work/src/klum work/$c/klum; done

echo "== list"
python3 helm-schema-refs.py list work/released/klum | tee "$OUT/list.txt"
echo "== inline"
python3 helm-schema-refs.py inline work/inlined/klum | tee "$OUT/inline.txt" || fail "inline"
cp work/inlined/klum/values.schema.json "$OUT/inlined.values.schema.json"
grep -c '"\$ref": "http' work/inlined/klum/values.schema.json | sed 's/^/external refs left: /' | tee -a "$OUT/inline.txt"

# default: the chart's own values. deep: a number where a toleration key must be text (a rule from yannh's podspec).
short() { grep -v '^ *$' "$1" | tail -1 | tr '\t' ' ' | sed 's/^ *//' | cut -c1-300; }
: > "$OUT/output.txt"
printf 'helm\tchart\tvalues\texit\tlines\tlast_line\n' > "$OUT/results.tsv"
echo "== render"
for v in "${HELMS[@]}"; do for c in released inlined; do for case in default deep deep+skip; do
  args=()
  case $case in deep*) args+=(--set 'tolerations[0].key=5') ;; esac
  [[ $case == *skip ]] && args+=(--skip-schema-validation)
  o=work/$v-$c-$case
  "bin/helm-$v" template klum work/$c/klum --kube-version $KUBE "${args[@]}" > "$o.yaml" 2> "$o.err"; rc=$?
  { echo "\$ helm-$v template klum ($c) ${args[*]}"; echo "exit $rc"; cat "$o.err"; echo; } >> "$OUT/output.txt"
  printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$v" "$c" "$case" "$rc" "$(wc -l < "$o.yaml")" "$([ $rc = 0 ] || short "$o.err")" | tee -a "$OUT/results.tsv"
done; done; done

echo "== same manifest as the released chart on the old Helm?"
for p in "v4.3.2 v4.3.3" "v3.22.1 v3.22.2"; do
  read -r a b <<< "$p"
  if [ -s "work/$a-released-default.yaml" ] && cmp -s "work/$a-released-default.yaml" "work/$b-inlined-default.yaml"; then echo "$a released = $b inlined"
  else echo "$a released != $b inlined"; diff "work/$a-released-default.yaml" "work/$b-inlined-default.yaml" | head -10; fi
done | tee "$OUT/same.txt"
grep -q '!=' "$OUT/same.txt" && fail "manifest differs"

code() { awk -F'\t' -v h="$1" -v c="$2" -v k="$3" '$1==h && $2==c && $3==k {print $4}' "$OUT/results.tsv"; }
for v in v4.3.2 v3.22.1; do [ "$(code $v released default)" = 0 ] || fail "$v: the released chart should render"; done
for v in v4.3.3 v3.22.2; do
  [ "$(code $v released default)" != 0 ] || fail "$v: the released chart should be refused"
  [ "$(code $v inlined default)" = 0 ] || fail "$v: the inlined chart should render"
  [ "$(code $v inlined deep)" != 0 ] || fail "$v: the inlined chart should refuse the wrong value"
done
[ $BAD = 0 ] && echo "ALL CHECKS PASSED"
exit $BAD
