#!/usr/bin/env bash
# Helm 4.3.3 and 3.22.2 stopped loading external $refs in values.schema.json. Which fix keeps the value checks on?
#
# Part A: one small chart, its schema written five ways, on Helm 4.3.2, 4.3.3, 3.22.1 and 3.22.2.
# Part B: three published charts (immich, authelia, dagster-user-deployments), as released and after helm-schema-refs.py.
# Part C: the small chart as three Argo CD Applications, upgraded from Argo CD 3.6.4 (Helm 4.3.2) to 3.6.6 (Helm 4.3.3).
# SCREENSHOTS=1 also saves pictures of the Argo CD page. Uses the current kubectl context for part C (check.sh makes a kind cluster). Output: $OUT (run.log, *.tsv, raw files).
set -uo pipefail
export LC_ALL=C
cd "$(dirname "$0")"
OUT=${OUT:-evidence/local}
REPO=${REPO:-https://github.com/Abhimanyu9988/showmerit}
REVISION=${REVISION:-main}
LABPATH=labs/helm-4-3-3-external-schema-ref-fixes
HELMS=(v4.3.2 v4.3.3 v3.22.1 v3.22.2)
ARGO_OLD=v3.6.4 ARGO_NEW=v3.6.6
KUBE=1.34.0
mkdir -p "$OUT" bin
OUT=$(cd "$OUT" && pwd)
rm -rf work; mkdir -p work
exec > >(tee "$OUT/run.log") 2>&1
BAD=0
fail() { echo "CHECK FAILED: $*"; BAD=1; }
short() { grep -v '^ *$' "$1" | tail -1 | tr '\t' ' ' | sed 's/^ *//' | cut -c1-420; }

echo "== versions"
for v in "${HELMS[@]}"; do
  if [ ! -x "bin/helm-$v" ]; then
    curl -fsSL "https://get.helm.sh/helm-$v-linux-amd64.tar.gz" -o "work/$v.tgz" || { echo "CHECK FAILED: no Helm $v"; exit 1; }
    want=$(curl -fsSL "https://get.helm.sh/helm-$v-linux-amd64.tar.gz.sha256sum" | cut -d' ' -f1)
    [ "$want" = "$(sha256sum "work/$v.tgz" | cut -d' ' -f1)" ] || { echo "CHECK FAILED: checksum of Helm $v"; exit 1; }
    tar -xzf "work/$v.tgz" -C work linux-amd64/helm && mv work/linux-amd64/helm "bin/helm-$v"
  fi
  echo "   $("bin/helm-$v" version --template '{{.Version}} ({{.GitCommit}})')"
done
helm() { local v=$1; shift; "bin/helm-$v" "$@"; }
echo "   $(python3 --version), $(uname -sr), started $(date -u +%FT%TZ)"

# ---------------------------------------------------------------------------------------------------------------- A
echo; echo "== A. one small chart, five ways to write the same schema (helm template)"
# bundled-other-id: the bundled copy keeps an $id that isn't the address the $ref asks for
cp -r charts/bundled work/bundled-other-id
sed -i 's#"\$id": "\(.*\)/app-values.json"#"$id": "\1/v1/app-values.json"#' work/bundled-other-id/values.schema.json
python3 - <<'PY' || fail "charts/inlined isn't what helm-schema-refs.py writes"
import json, pathlib, shutil, subprocess, sys
shutil.copytree("charts/remote", "work/inlined-again")
subprocess.run([sys.executable, "helm-schema-refs.py", "inline", "work/inlined-again"], check=True)
a, b = (json.loads(pathlib.Path(p, "values.schema.json").read_text()) for p in ("work/inlined-again", "charts/inlined"))
sys.exit(a != b)
PY
printf 'helm\tschema\tvalues\texit\tlast_line\n' > "$OUT/a-cases.tsv"
for v in "${HELMS[@]}"; do
  for c in remote sibling inlined bundled bundled-other-id; do
    dir=charts/$c; [ -d "$dir" ] || dir=work/$c
    for case in good typo typo+skip; do
      args=(); [[ $case == typo* ]] && args+=(--set logLevel=verbos); [[ $case == *skip ]] && args+=(--skip-schema-validation)
      f="$OUT/a-$v-$c-$case.txt"
      helm "$v" template web "$dir" --kube-version $KUBE "${args[@]}" > work/o 2> work/e; rc=$?
      { echo "\$ helm-$v template web $c ${args[*]}"; echo "exit $rc"; cat work/e; grep -A1 'LOG_LEVEL' work/o; } > "$f"
      said=$([ $rc = 0 ] && grep -o 'LOG_LEVEL, value: "[a-z]*"' work/o || short work/e)
      printf '%s\t%s\t%s\t%s\t%s\n' "$v" "$c" "$case" "$rc" "$said" | tee -a "$OUT/a-cases.tsv"
    done
  done
done
echo "-- helm lint on the chart with the remote \$ref"
for v in "${HELMS[@]}"; do helm "$v" lint charts/remote > "$OUT/a-lint-$v.txt" 2>&1; echo "   $v lint exit $?: $(grep -m1 -i 'ERROR' "$OUT/a-lint-$v.txt" | cut -c1-200)"; done

echo "-- helm-schema-refs.py on the file next to the schema, and on a subchart packed as charts/web-0.1.0.tgz"
cp -r charts/sibling work/sibling-fixed
python3 helm-schema-refs.py inline work/sibling-fixed | sed 's/^/   /'
mkdir -p work/parent/charts
printf 'apiVersion: v2\nname: parent\nversion: 0.1.0\ndependencies: [{ name: web, version: 0.1.0 }]\n' > work/parent/Chart.yaml
helm v4.3.3 package charts/remote -d work/parent/charts >/dev/null
echo "   parent holds: $(ls work/parent/charts)"
python3 helm-schema-refs.py list work/parent | sed 's/^/   list: /'
cp -r work/parent work/parent-fixed; python3 helm-schema-refs.py inline work/parent-fixed | grep -v downloading | sed 's/^/   /'
printf 'helm\tchart\tvalues\texit\tlast_line\n' > "$OUT/a-script.tsv"
for v in v4.3.3 v3.22.2; do for c in sibling-fixed parent parent-fixed; do for case in good typo; do
  key=logLevel; [[ $c == parent* ]] && key=web.logLevel
  args=(); [ $case = typo ] && args=(--set $key=verbos)
  helm "$v" template web work/$c --kube-version $KUBE "${args[@]}" > work/o 2> work/e; rc=$?
  said=$([ $rc = 0 ] && grep -o 'LOG_LEVEL, value: "[a-z]*"' work/o || short work/e)
  printf '%s\t%s\t%s\t%s\t%s\n' "$v" "$c" "$case" "$rc" "$said" | tee -a "$OUT/a-script.tsv"
done; done; done

# ---------------------------------------------------------------------------------------------------------------- B
echo; echo "== B. three published charts"
pull() { # <name> <helm pull args...>
  local n=$1; shift
  echo "   \$ helm pull $*"
  mkdir -p "work/dl"; helm v4.3.3 pull "$@" -d work/dl > "$OUT/b-pull-$n.txt" 2>&1 || { cat "$OUT/b-pull-$n.txt"; fail "could not pull $n"; return 1; }
  mkdir -p "work/released" "work/fixed"
  tar -xzf work/dl/"$n"-*.tgz -C work/released && cp -r "work/released/$n" "work/fixed/$n"
  ( cd work/dl && sha256sum "$n"-*.tgz )
}
pull immich oci://ghcr.io/immich-app/immich-charts/immich --version 0.13.4
pull authelia authelia --repo https://charts.authelia.com --version 0.11.23
pull dagster-user-deployments dagster-user-deployments --repo https://dagster-io.github.io/helm --version 1.13.31
declare -A OKV=([immich]="--set immich.persistence.library.existingClaim=library" [authelia]="" [dagster-user-deployments]="")
declare -A BADV=([immich]="server.controllers.main.replicaz=2" [authelia]="pod.autoscaling.behavior=fast" [dagster-user-deployments]="imagePullSecrets[0].name=5")
CHARTS="immich authelia dagster-user-deployments"

for c in $CHARTS; do echo "   $c is rendered with: ${OKV[$c]:-its default values}; its wrong value: ${BADV[$c]}"; done
echo "-- helm-schema-refs.py list, on the downloaded archives"
for c in $CHARTS; do python3 helm-schema-refs.py list work/dl/$c-*.tgz > "$OUT/b-list-$c.txt"; echo "   $c: exit $?, $(tail -1 "$OUT/b-list-$c.txt")"; sed 's/^/      /' "$OUT/b-list-$c.txt" | head -4; done
echo "-- helm-schema-refs.py inline, on a copy"
for c in $CHARTS; do
  python3 helm-schema-refs.py inline "work/fixed/$c" > "$OUT/b-inline-$c.txt" 2>&1 || fail "inline $c"
  echo "   $c: $(grep -c downloading "$OUT/b-inline-$c.txt") files downloaded once"; grep -v downloading "$OUT/b-inline-$c.txt" | sed 's/^/      /'
  python3 helm-schema-refs.py list "work/fixed/$c" | tail -1 | sed 's/^/      after: /'
done

# authelia writes new random keys on every render: hide them before comparing
norm() { sed -E 's/^( *[a-z_.]*\.key: ).*/\1RANDOM/; s/^( *authelia.com\/checksum-secret: ).*/\1RANDOM/' "$1"; }
printf 'chart\tcopy\thelm\tvalues\texit\tlines\tlast_line\n' > "$OUT/b-cases.tsv"
for c in $CHARTS; do
  for copy in released fixed; do
    for v in "${HELMS[@]}"; do
      for case in good bad bad+skip; do
        args=(${OKV[$c]}); [[ $case == bad* ]] && args+=(--set "${BADV[$c]}"); [[ $case == *skip ]] && args+=(--skip-schema-validation)
        o="work/b-$c-$copy-$v-$case"
        helm "$v" template app "work/$copy/$c" --kube-version $KUBE "${args[@]}" > "$o.yaml" 2> "$o.err"; rc=$?
        printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$c" "$copy" "$v" "$case" "$rc" "$(wc -l < "$o.yaml")" "$([ $rc = 0 ] || short "$o.err")" | tee -a "$OUT/b-cases.tsv"
        { echo "\$ helm-$v template app $c ${args[*]}   ($copy)"; echo "exit $rc"; cat "$o.err"; echo; } >> "$OUT/b-output-$c.txt"
      done
    done
  done
done
echo "-- same manifests? released chart on the old Helm vs fixed chart on the new one"
for c in $CHARTS; do for p in "v4.3.2 v4.3.3" "v3.22.1 v3.22.2"; do
  read -r a b <<< "$p"
  if diff <(norm "work/b-$c-released-$a-good.yaml") <(norm "work/b-$c-fixed-$b-good.yaml") > "$OUT/b-diff-$c-$b.txt"; then echo "   $c: $a released = $b fixed, $(wc -l < "work/b-$c-fixed-$b-good.yaml") lines"; else fail "$c: $a and $b manifests differ"; fi
done; done
echo "-- the immich typo, replicaz=2 for replicas=2, on 4.3.3 with --skip-schema-validation"
R=(${OKV[immich]} --kube-version $KUBE --skip-schema-validation)
helm v4.3.3 template app work/released/immich "${R[@]}" > work/plain.yaml
helm v4.3.3 template app work/released/immich "${R[@]}" --set server.controllers.main.replicaz=2 > work/typo.yaml
helm v4.3.3 template app work/released/immich "${R[@]}" --set server.controllers.main.replicas=2 > work/right.yaml
{ for f in plain typo right; do echo "$f: $(wc -l < work/$f.yaml) lines, replicas: $(grep -E '^  replicas:' work/$f.yaml | tr -s ' ' | tr '\n' ' ')"; done
  cmp -s work/plain.yaml work/typo.yaml && echo "typo and plain are the same manifest: the typo was dropped without a word"; } | tee "$OUT/b-immich-typo.txt" | sed 's/^/   /'

echo "-- no network at all (docker run --network none)"
offline() { # <helm> <copy> <chart>
  docker run --rm --network none -v "$PWD/bin:/h:ro" -v "$PWD/work/$2/$3:/c:ro" busybox:1.37 "/h/helm-$1" template app /c --kube-version $KUBE ${OKV[$3]} > work/off 2> work/offe
  local rc=$?; printf '   %s %s %s: exit %s %s\n' "$3" "$2" "$1" "$rc" "$([ $rc = 0 ] && echo "$(wc -l < work/off) lines" || short work/offe)"
}
{ for c in $CHARTS; do offline v4.3.2 released $c; offline v4.3.3 fixed $c; done; } | tee "$OUT/b-offline.txt"
echo "-- seconds for helm template, 10 renders each"
python3 - "$OUT/b-seconds.tsv" "$KUBE" <<'PY'
import statistics, subprocess, sys, time
out = open(sys.argv[1], "w"); out.write("chart\thelm\tcopy\tmedian_s\tmin_s\tmax_s\n")
extra = {"immich": ["--set", "immich.persistence.library.existingClaim=library"]}
for c in ("immich", "authelia", "dagster-user-deployments"):
    for v, copy in (("v4.3.2", "released"), ("v4.3.3", "fixed")):
        t = []
        for _ in range(10):
            s = time.perf_counter()
            subprocess.run([f"bin/helm-{v}", "template", "app", f"work/{copy}/{c}", "--kube-version", sys.argv[2], *extra.get(c, [])], check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
            t.append(time.perf_counter() - s)
        line = f"{c}\t{v}\t{copy}\t{statistics.median(t):.2f}\t{min(t):.2f}\t{max(t):.2f}"
        out.write(line + "\n"); print("   " + line)
PY

# ---------------------------------------------------------------------------------------------------------------- C
echo; echo "== C. Argo CD $ARGO_OLD -> $ARGO_NEW, three Applications from $REPO @ $REVISION"
K="kubectl -n argocd"
argo_install() {
  kubectl apply -n argocd --server-side --force-conflicts -f "https://raw.githubusercontent.com/argoproj/argo-cd/$1/manifests/install.yaml" >/dev/null 2>&1 || return 1
  for d in deploy/argocd-redis deploy/argocd-repo-server deploy/argocd-server statefulset/argocd-application-controller; do $K rollout status $d --timeout=300s >/dev/null || return 1; done
  echo "   Argo CD image $($K get deploy argocd-repo-server -o jsonpath='{.spec.template.spec.containers[0].image}'), its Helm: $($K exec deploy/argocd-repo-server -c argocd-repo-server -- helm version --short 2>/dev/null)"
}
APPS="remote inlined bundled"
printf 'step\tapp\tsync\thealth\tlog_level_in_cluster\tready\tcondition\n' > "$OUT/c-apps.tsv"
state() { # <step>: one row per app
  for a in $APPS; do
    local j; j=$($K get application $a -o json)
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$1" "$a" "$(jq -r '.status.sync.status' <<< "$j")" "$(jq -r '.status.health.status' <<< "$j")" \
      "$(kubectl -n $a get deploy $a -o jsonpath='{.spec.template.spec.containers[0].env[0].value}' 2>/dev/null)" \
      "$(kubectl -n $a get deploy $a -o jsonpath='{.status.readyReplicas}' 2>/dev/null)" \
      "$(jq -r '[.status.conditions[]? | "\(.type): \(.message)"] | join(" | ")' <<< "$j" | tr '\n\t' '  ' | sed -E 's/.*(Error: values don.t meet)/\1/; s/  +/ /g' | cut -c1-420)" | tee -a "$OUT/c-apps.tsv"
    echo "$j" | jq '{sync: .status.sync.status, health: .status.health, conditions: .status.conditions, helm: .spec.source.helm}' > "$OUT/c-$1-$a.json"
  done
}
refresh() { # hard refresh, then wait until Argo CD has compared again
  for a in $APPS; do $K annotate application $a argocd.argoproj.io/refresh=hard --overwrite >/dev/null; done
  for a in $APPS; do for _ in $(seq 1 60); do [ -z "$($K get application $a -o jsonpath='{.metadata.annotations.argocd\.argoproj\.io/refresh}')" ] && break; sleep 2; done; done
  sleep 10
}
settle() { for a in "$@"; do for _ in $(seq 1 60); do [ "$($K get application $a -o jsonpath='{.status.sync.status}/{.status.health.status}')" = Synced/Healthy ] && break; sleep 3; done; done; }
kubectl create namespace argocd >/dev/null
argo_install $ARGO_OLD || { echo "CHECK FAILED: Argo CD $ARGO_OLD didn't install"; exit 1; }
if [ "${SCREENSHOTS:-0}" = 1 ]; then   # let a browser read this throwaway Argo CD without signing in
  $K patch cm argocd-cm --type merge -p '{"data":{"users.anonymous.enabled":"true"}}' >/dev/null
  $K patch cm argocd-rbac-cm --type merge -p '{"data":{"policy.default":"role:readonly"}}' >/dev/null
  python3 -m venv work/venv && work/venv/bin/pip install -q playwright==1.55.0 || echo "   no playwright, so no screenshots"
fi
shoot() { # <step> [app]; a missing screenshot never fails the lab
  [ "${SCREENSHOTS:-0}" = 1 ] || return 0
  $K port-forward svc/argocd-server 18443:443 >/dev/null 2>&1 & local pf=$!
  sleep 4; timeout 120 work/venv/bin/python screenshots.py https://127.0.0.1:18443 "$OUT" "$@" 2>&1 | tail -3
  kill $pf; wait $pf 2>/dev/null; return 0
}
for _ in $(seq 1 30); do $K get appproject default >/dev/null 2>&1 && break; sleep 2; done
for a in $APPS; do kubectl apply -f - >/dev/null <<YAML
apiVersion: argoproj.io/v1alpha1
kind: Application
metadata: { name: $a, namespace: argocd }
spec:
  project: default
  source: { repoURL: $REPO, targetRevision: $REVISION, path: $LABPATH/charts/$a }
  destination: { server: https://kubernetes.default.svc, namespace: $a }
  syncPolicy: { automated: {}, syncOptions: [CreateNamespace=true] }
YAML
done
settle $APPS
echo "-- 1. on $ARGO_OLD"; state 1-old-argo
[ "$(grep -c 'Synced.Healthy' "$OUT/c-apps.tsv")" = 3 ] || { echo "CHECK FAILED: the apps never got Synced on $ARGO_OLD"; exit 1; }
argo_install $ARGO_NEW || { echo "CHECK FAILED: Argo CD $ARGO_NEW didn't install"; exit 1; }
sleep 30
echo "-- 2. upgraded to $ARGO_NEW, 30 s later, nothing else touched"; state 2-upgraded
refresh; echo "-- 3. after a hard refresh"; state 3-hard-refresh; shoot 3 remote
$K patch application remote --type merge -p '{"spec":{"source":{"helm":{"skipSchemaValidation":true}}}}' >/dev/null
settle remote; echo "-- 4. skipSchemaValidation: true on the app with the remote \$ref"; state 4-skip-on-remote
for a in $APPS; do $K patch application $a --type merge -p '{"spec":{"source":{"helm":{"parameters":[{"name":"logLevel","value":"verbos"}]}}}}' >/dev/null; done
refresh; sleep 40
echo "-- 5. somebody sets logLevel to verbos on all three"; state 5-typo; shoot 5 inlined
for a in $APPS; do $K patch application $a --type merge -p '{"spec":{"source":{"helm":{"parameters":[{"name":"logLevel","value":"warn"}]}}}}' >/dev/null; done
refresh; settle $APPS; sleep 15
echo "-- 6. the typo fixed: warn"; state 6-fixed-value

echo; echo "== the results the README and article rest on"
python3 - "$OUT" <<'PY' || BAD=1
import csv, sys
out = sys.argv[1]
def rows(name): return list(csv.DictReader(open(f"{out}/{name}"), delimiter="\t", quoting=csv.QUOTE_NONE))
ok = True
def check(text, good):
    global ok
    ok &= bool(good); print(("   ok    " if good else "   WRONG ") + text)
new, old = ("v4.3.3", "v3.22.2"), ("v4.3.2", "v3.22.1")
A = {(r["helm"], r["schema"], r["values"]): r for r in rows("a-cases.tsv")}
for v in old: check(f"{v}: remote $ref renders, and the typo is refused", A[v, "remote", "good"]["exit"] == "0" and "must be one of" in A[v, "remote", "typo"]["last_line"])
for v in new:
    check(f"{v}: remote $ref refused", "not supported" in A[v, "remote", "good"]["last_line"])
    for c in ("inlined", "bundled"): check(f"{v}: {c} renders, and the typo is refused", A[v, c, "good"]["exit"] == "0" and "must be one of" in A[v, c, "typo"]["last_line"])
    check(f"{v}: skip renders the typo", "verbos" in A[v, "remote", "typo+skip"]["last_line"])
    check(f"{v}: sibling file and bundled copy with another $id refused", all(A[v, c, "good"]["exit"] == "1" for c in ("sibling", "bundled-other-id")))
for v in old: check(f"{v}: sibling file refused too", A[v, "sibling", "good"]["exit"] == "1")
S = {(r["helm"], r["chart"], r["values"]): r for r in rows("a-script.tsv")}
for v in new:
    check(f"{v}: after inline, the sibling file and the packed subchart render and refuse the typo; the subchart as it was is refused",
          all(S[v, c, "good"]["exit"] == "0" and "must be one of" in S[v, c, "typo"]["last_line"] for c in ("sibling-fixed", "parent-fixed")) and "not supported" in S[v, "parent", "good"]["last_line"])
B = {(r["chart"], r["copy"], r["helm"], r["values"]): r for r in rows("b-cases.tsv")}
for c in ("immich", "authelia", "dagster-user-deployments"):
    for o, n in (("v4.3.2", "v4.3.3"), ("v3.22.1", "v3.22.2")):
        check(f"{c}: released renders on {o}, refused on {n}; fixed renders on {n}", (B[c, "released", o, "good"]["exit"], B[c, "released", n, "good"]["exit"], B[c, "fixed", n, "good"]["exit"]) == ("0", "1", "0"))
        r, f = B[c, "released", o, "bad"], B[c, "fixed", n, "bad"]
        check(f"{c}: bad value refused with the same words on {o} released and {n} fixed: {f['last_line'][:90]}", r["exit"] == f["exit"] == "1" and r["last_line"] == f["last_line"] and "not supported" not in f["last_line"])
C = {(r["step"][0], r["app"]): r for r in rows("c-apps.tsv")}
check("Argo CD: all three Synced and Healthy before the upgrade", all(C["1", a]["sync"] + C["1", a]["health"] == "SyncedHealthy" for a in ("remote", "inlined", "bundled")))
check("Argo CD: after the refresh only the remote one can't be compared", "not supported" in C["3", "remote"]["condition"] and all(C["3", a]["sync"] == "Synced" for a in ("inlined", "bundled")))
check("Argo CD: skipSchemaValidation brings it back", C["4", "remote"]["sync"] == "Synced")
check("Argo CD: the typo is deployed with skip, held back by the other two", C["5", "remote"]["log_level_in_cluster"] == "verbos" and all(C["5", a]["log_level_in_cluster"] == "info" and "must be one of" in C["5", a]["condition"] for a in ("inlined", "bundled")))
check("Argo CD: all three run warn at the end", all(C["6", a]["log_level_in_cluster"] == "warn" and C["6", a]["sync"] == "Synced" for a in ("remote", "inlined", "bundled")))
sys.exit(not ok)
PY
rm -rf work
echo; [ $BAD = 0 ] && echo "ALL CHECKS PASSED in ${SECONDS}s" || echo "CHECK FAILED, see above"
exit $BAD
