#!/usr/bin/env bash
# Which Helm comes with each Argo CD release, and does it still render a chart whose schema has a $ref to a URL?
# Part 1: the helm binary inside each Argo CD image, against five charts.
# Part 2: plain Helm 4.2.4 and 3.19.5, the versions Argo CD's 3.5 and 3.4 branches were offered next.
# Part 3: one Argo CD on a throwaway kind cluster, upgraded 3.5.10 -> 3.5.13 -> 3.6.7, with a hard refresh each time.
# No cloud account. Needs Docker, kind, kubectl, jq, curl and tar.
set -uo pipefail
export LC_ALL=C
cd "$(dirname "$0")"
OUT=${OUT:-evidence/local}
CHARTS=$(cd ../helm-4-3-3-external-schema-ref-fixes/charts && pwd)
mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd)
exec > >(tee "$OUT/run.log") 2>&1
WORK=$(mktemp -d); chmod 755 "$WORK"; BAD=0
KUBE=1.34.0
VERSIONS=${VERSIONS:-"v3.4.16 v3.4.17 v3.4.18 v3.4.19 v3.5.10 v3.5.11 v3.5.12 v3.5.13 v3.6.4 v3.6.5 v3.6.6 v3.6.7 v3.7.0-rc1"}
IMG=quay.io/argoproj/argocd
echo "started $(date -u +%FT%TZ), $(docker version --format '{{.Server.Version}}')"

echo "== two public charts, as released"
docker pull -q $IMG:v3.6.4 >/dev/null || exit 1
mkdir -p "$WORK/dl"; chmod 777 "$WORK/dl"
pull() { # <chart> <helm pull args...>: up to 5 tries, and the error is shown
  local n=$1; shift
  for try in 1 2 3 4 5; do
    docker run --rm -v "$WORK/dl:/dl" -e HOME=/tmp --entrypoint helm $IMG:v3.6.4 pull "$@" -d /dl > "$WORK/p" 2>&1 && return 0
    echo "   $n, try $try: $(tail -1 "$WORK/p" | cut -c1-300)"; sleep 15
  done
}
pull immich oci://ghcr.io/immich-app/immich-charts/immich --version 0.13.4
pull authelia authelia --repo https://charts.authelia.com --version 0.11.23
mkdir -p "$WORK/charts"; for f in "$WORK"/dl/*.tgz; do (cd "$WORK/dl" && sha256sum "$(basename "$f")"); tar -xzf "$f" -C "$WORK/charts"; done
[ -d "$WORK/charts/immich" ] && [ -d "$WORK/charts/authelia" ] || { echo "CHECK FAILED: public charts not downloaded"; exit 1; }
chmod -R a+rX "$WORK/charts"

printf 'argo_cd\tbundled_helm\timage_digest\timage_created\n' > "$OUT/versions.tsv"
printf 'argo_cd\tchart\tvalues\texit\tresult\n' > "$OUT/render.tsv"
for v in $VERSIONS; do
  echo; echo "== Argo CD $v"
  if ! docker pull -q $IMG:$v > "$WORK/pull" 2>&1; then
    printf '%s\tNO IMAGE\t-\t-\n' "$v" | tee -a "$OUT/versions.tsv"; cut -c1-200 "$WORK/pull"; continue
  fi
  hv=$(docker run --rm --entrypoint helm $IMG:$v version --template '{{.Version}}' 2>/dev/null)
  [ -n "$hv" ] || { echo "CHECK FAILED: no helm version in $v"; BAD=1; }
  printf '%s\t%s\t%s\t%s\n' "$v" "$hv" "$(docker image inspect -f '{{index .RepoDigests 0}}' $IMG:$v | cut -d@ -f2)" "$(docker image inspect -f '{{.Created}}' $IMG:$v)" | tee -a "$OUT/versions.tsv"
  for c in remote inlined bundled immich authelia; do
    dir=$CHARTS/$c; [ -d "$dir" ] || dir=$WORK/charts/$c
    for case in good typo skip; do
      args=()
      [ $c = immich ] && args+=(--set immich.persistence.library.existingClaim=library)
      if [ $case != good ]; then case $c in immich) args+=(--set server.controllers.main.replicaz=2);; authelia) args+=(--set pod.autoscaling.behavior=fast);; *) args+=(--set logLevel=verbos);; esac; fi
      [ $case = skip ] && args+=(--skip-schema-validation)
      docker run --rm -v "$dir:/c:ro" -e HOME=/tmp --entrypoint helm $IMG:$v template web /c --kube-version $KUBE "${args[@]}" > "$WORK/o" 2> "$WORK/e"; rc=$?
      if [ $rc = 0 ]; then said="renders"
      elif grep -q 'external schema \$ref resolution is not supported' "$WORK/e"; then said="refused: external schema \$ref resolution is not supported"
      else said="refused: $(grep -v '^ *$' "$WORK/e" | tail -1 | tr '\t' ' ' | sed 's/^ *//' | cut -c1-200)"; fi
      printf '%s\t%s\t%s\t%s\t%s\n' "$v" "$c" "$case" "$rc" "$said" | tee -a "$OUT/render.tsv"
      [ $c = remote ] && [ $case = good ] && { echo "\$ helm template web remote   (Helm in Argo CD $v)"; echo "exit $rc"; cat "$WORK/e"; } > "$OUT/remote-$v.txt"
    done
  done
  docker image rm -f $IMG:$v >/dev/null 2>&1
done
echo; echo "== 2. plain Helm"
printf 'helm\tchart\texit\tresult\n' > "$OUT/plain-helm.tsv"
for h in v4.2.1 v4.2.4 v3.19.4 v3.19.5 v4.3.3; do
  f=helm-$h-linux-amd64.tar.gz
  curl -fsSL "https://get.helm.sh/$f" -o "$WORK/$f" || { echo "CHECK FAILED: no Helm $h"; BAD=1; continue; }
  [ "$(curl -fsSL "https://get.helm.sh/$f.sha256sum" | cut -d' ' -f1)" = "$(sha256sum "$WORK/$f" | cut -d' ' -f1)" ] || { echo "CHECK FAILED: checksum of Helm $h"; BAD=1; continue; }
  mkdir -p "$WORK/$h"; tar -xzf "$WORK/$f" -C "$WORK/$h"
  for c in remote inlined immich authelia; do
    dir=$CHARTS/$c; [ -d "$dir" ] || dir=$WORK/charts/$c
    args=(); [ $c = immich ] && args+=(--set immich.persistence.library.existingClaim=library)
    "$WORK/$h/linux-amd64/helm" template web "$dir" --kube-version $KUBE "${args[@]}" > "$WORK/o" 2> "$WORK/e"; rc=$?
    if [ $rc = 0 ]; then said=renders; elif grep -q 'external schema \$ref resolution is not supported' "$WORK/e"; then said='refused: external schema $ref resolution is not supported'; else said="refused: $(tail -1 "$WORK/e" | tr '\t' ' ' | cut -c1-200)"; fi
    printf '%s\t%s\t%s\t%s\n' "$h" "$c" "$rc" "$said" | tee -a "$OUT/plain-helm.tsv"
  done
done

echo; echo "== 3. the same upgrade in a running Argo CD"
kind create cluster --name argo-helm-lab --image kindest/node:v1.34.0 --wait 120s >/dev/null 2>&1 || { echo "CHECK FAILED: no kind cluster"; exit 1; }
kubectl config use-context kind-argo-helm-lab >/dev/null
K="kubectl -n argocd"; kubectl create namespace argocd >/dev/null
APPS="remote inlined"
printf 'argo_cd\thelm_in_repo_server\tapp\tsync\thealth\tready_pods\tcondition\n' > "$OUT/cluster.tsv"
for v in v3.5.10 v3.5.13 v3.6.7; do
  kubectl apply -n argocd --server-side --force-conflicts -f "https://raw.githubusercontent.com/argoproj/argo-cd/$v/manifests/install.yaml" >/dev/null 2>&1 || { echo "CHECK FAILED: install $v"; BAD=1; }
  for d in deploy/argocd-redis deploy/argocd-repo-server deploy/argocd-server statefulset/argocd-application-controller; do $K rollout status $d --timeout=300s >/dev/null || { echo "CHECK FAILED: $v $d"; BAD=1; }; done
  for _ in $(seq 1 30); do $K get appproject default >/dev/null 2>&1 && break; sleep 2; done
  hv=$($K exec deploy/argocd-repo-server -c argocd-repo-server -- helm version --template '{{.Version}}' 2>/dev/null)
  if [ $v = v3.5.10 ]; then for a in $APPS; do kubectl apply -f - >/dev/null <<YAML
apiVersion: argoproj.io/v1alpha1
kind: Application
metadata: { name: $a, namespace: argocd }
spec:
  project: default
  source: { repoURL: "https://github.com/Abhimanyu9988/showmerit", targetRevision: main, path: labs/helm-4-3-3-external-schema-ref-fixes/charts/$a }
  destination: { server: "https://kubernetes.default.svc", namespace: $a }
  syncPolicy: { automated: {}, syncOptions: ["CreateNamespace=true"] }
YAML
  done; for a in $APPS; do for _ in $(seq 1 80); do [ "$($K get application $a -o jsonpath='{.status.sync.status}/{.status.health.status}')" = Synced/Healthy ] && break; sleep 3; done; done; fi
  for a in $APPS; do $K annotate application $a argocd.argoproj.io/refresh=hard --overwrite >/dev/null; done
  for a in $APPS; do for _ in $(seq 1 90); do [ -z "$($K get application $a -o jsonpath='{.metadata.annotations.argocd\.argoproj\.io/refresh}')" ] && break; sleep 2; done; done
  sleep 20
  for a in $APPS; do
    j=$($K get application $a -o json); echo "$j" | jq '{sync: .status.sync.status, health: .status.health.status, conditions: [.status.conditions[]? | {type, message}]}' > "$OUT/cluster-$v-$a.json"
    if grep -q 'external schema $ref resolution is not supported' "$OUT/cluster-$v-$a.json"; then cond='external schema $ref resolution is not supported'
    else cond=$(jq -r '[.conditions[].type]|join(",")' "$OUT/cluster-$v-$a.json"); cond=${cond:-none}; fi
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$v" "$hv" "$a" "$(jq -r .sync "$OUT/cluster-$v-$a.json")" "$(jq -r .health "$OUT/cluster-$v-$a.json")" "$(kubectl -n $a get deploy $a -o jsonpath='{.status.readyReplicas}' 2>/dev/null)" "$cond" | tee -a "$OUT/cluster.tsv"
  done
done
kind delete cluster --name argo-helm-lab >/dev/null 2>&1

rm -rf "$WORK" 2>/dev/null
echo; for f in versions render plain-helm cluster; do echo "sha256 of $f.tsv: $(sha256sum < "$OUT/$f.tsv")"; done
[ $BAD = 0 ] && echo "DONE" || { echo "CHECK FAILED"; exit 1; }
