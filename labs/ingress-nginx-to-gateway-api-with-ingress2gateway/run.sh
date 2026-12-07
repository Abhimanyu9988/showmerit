#!/usr/bin/env bash
# ingress-nginx -> Gateway API with ingress2gateway, measured by requests, not by YAML.
# 1. Install ingress-nginx and Envoy Gateway side by side, plus two echo apps that report the path they received.
# 2. Apply 8 everyday Ingress setups (ingresses.yaml). Convert them with ingress2gateway, unchanged, and apply the output.
# 3. Send the same 23 requests (requests.tsv) to both, from a pod inside the cluster, and compare what came back:
#    status, Location, Access-Control-Allow-Origin, which app answered, and the path the app saw.
# 4. Apply the Gateway API fix for any rewrite the tool flagged, and send those requests again.
# Needs kubectl, helm, jq, curl and Go, and a current kubectl context (check.sh makes a kind cluster).
set -uo pipefail
cd "$(dirname "$0")"
OUT=${OUT:-evidence/local}; mkdir -p "$OUT"
exec > >(tee "$OUT/run.log") 2>&1
I2GW=${I2GW_VERSION:-v1.2.0}
gh_api() { curl -fsSL ${GITHUB_TOKEN:+-H "Authorization: Bearer $GITHUB_TOKEN"} "https://api.github.com/repos/$1"; }
NGINX=${NGINX_TAG:-$(gh_api 'kubernetes/ingress-nginx/releases?per_page=40' | jq -r '[.[]|select(.prerelease|not)|select(.tag_name|startswith("controller-v"))][0].tag_name')}
EG=${EG_VERSION:-$(gh_api 'envoyproxy/gateway/releases/latest' | jq -r .tag_name)}
fail() { echo "STOP: $*"; exit 1; }

echo "== versions"
echo "   ingress-nginx: $NGINX | Envoy Gateway: $EG | ingress2gateway: $I2GW"
echo "   $(kubectl version 2>/dev/null | grep -i server) | $(helm version --short) | $(go version)"
echo "   started $(date -u +%FT%TZ)"
[ -n "$NGINX" ] && [ "$NGINX" != null ] && [ -n "$EG" ] && [ "$EG" != null ] || fail "could not read release versions"

echo "== install ingress2gateway $I2GW"
GOTOOLCHAIN=auto go install "github.com/kubernetes-sigs/ingress2gateway@$I2GW" || fail "go install"
export PATH="$(go env GOPATH)/bin:$PATH"

echo "== install ingress-nginx $NGINX"
kubectl apply -f "https://raw.githubusercontent.com/kubernetes/ingress-nginx/$NGINX/deploy/static/provider/cloud/deploy.yaml" >/dev/null || fail "ingress-nginx manifest"
kubectl -n ingress-nginx wait --for=condition=complete job --all --timeout=180s
kubectl -n ingress-nginx rollout status deploy/ingress-nginx-controller --timeout=240s || fail "ingress-nginx not ready"

echo "== install Envoy Gateway $EG (also installs the Gateway API CRDs)"
helm install eg oci://docker.io/envoyproxy/gateway-helm --version "$EG" -n envoy-gateway-system --create-namespace --wait --timeout 5m >/dev/null || fail "Envoy Gateway"
# ingress2gateway names the Gateway and its GatewayClass after the Ingress class ("nginx"). This GatewayClass hands
# that name to Envoy Gateway, with a ClusterIP Service because kind has no cloud load balancer.
kubectl apply -f - <<'EOF'
apiVersion: gateway.envoyproxy.io/v1alpha1
kind: EnvoyProxy
metadata: { name: clusterip, namespace: envoy-gateway-system }
spec:
  provider:
    type: Kubernetes
    kubernetes: { envoyService: { type: ClusterIP } }
---
apiVersion: gateway.networking.k8s.io/v1
kind: GatewayClass
metadata: { name: nginx }
spec:
  controllerName: gateway.envoyproxy.io/gatewayclass-controller
  parametersRef: { group: gateway.envoyproxy.io, kind: EnvoyProxy, name: clusterip, namespace: envoy-gateway-system }
EOF

echo "== apps and the 8 Ingresses"
kubectl apply -f apps.yaml >/dev/null
kubectl -n lab rollout status deploy/echo-a --timeout=180s; kubectl -n lab rollout status deploy/echo-b --timeout=180s
kubectl -n lab wait --for=condition=Ready pod/curl --timeout=180s || fail "curl pod"
for i in 1 2 3 4 5 6; do kubectl apply -f ingresses.yaml && break; echo "   webhook not ready, retry $i"; sleep 10; done
kubectl -n lab get ingress

echo "== convert with ingress2gateway (read from the cluster, default flags)"
echo "   \$ ingress2gateway print --providers=ingress-nginx -n lab"
ingress2gateway print --providers=ingress-nginx -n lab > "$OUT/gateway-api.yaml" 2> "$OUT/ingress2gateway-notes.txt"
echo "   exit $? | $(grep -c '^kind:' "$OUT/gateway-api.yaml") objects: $(grep '^kind:' "$OUT/gateway-api.yaml" | sort | uniq -c | tr -s ' ' | tr '\n' ',')"
echo "   notes printed by the tool:"; sed 's/^/   | /' "$OUT/ingress2gateway-notes.txt"
echo "== apply the output, unchanged"
kubectl apply -f "$OUT/gateway-api.yaml" 2>&1 | sed 's/^/   /'
kubectl -n lab wait --for=condition=Programmed gateway/nginx --timeout=240s || { kubectl -n lab describe gateway nginx; fail "Gateway not programmed"; }
kubectl -n lab get httproute -o json | jq -r '.items[] | "   route \(.metadata.name) hosts=\(.spec.hostnames|join(",")) accepted=\([.status.parents[]?.conditions[]?|select(.type=="Accepted")|.status]|join(","))"'

NG_URL=http://ingress-nginx-controller.ingress-nginx.svc.cluster.local
EG_SVC=$(kubectl -n envoy-gateway-system get svc -l gateway.envoyproxy.io/owning-gateway-name=nginx,gateway.envoyproxy.io/owning-gateway-namespace=lab -o jsonpath='{.items[0].metadata.name}')
GW_URL=http://$EG_SVC.envoy-gateway-system.svc.cluster.local
echo "   ingress-nginx: $NG_URL | gateway: $GW_URL"

# ask <base-url> <host> <method> <path> <h1> <h2>: prints status|location|acao|app|path the app saw
ask() {
  local args=(-s -m 10 -D - -o /tmp/body -X "$3" -H "Host: $2")
  [ "$5" != - ] && args+=(-H "$5"); [ "$6" != - ] && args+=(-H "$6")
  local raw; raw=$(kubectl -n lab exec curl -- sh -c 'curl "$@"; echo "@@BODY@@"; cat /tmp/body' _ "${args[@]}" "$1$4" 2>/dev/null | tr -d '\r')
  local head=${raw%%@@BODY@@*} body=${raw#*@@BODY@@}
  local st loc acao app path
  st=$(echo "$head" | awk 'toupper($1) ~ /^HTTP\// {s=$2} END {print s}')
  loc=$(echo "$head" | grep -i '^location:' | tail -1 | cut -d' ' -f2-)
  acao=$(echo "$head" | grep -i '^access-control-allow-origin:' | tail -1 | cut -d' ' -f2-)
  app=$(echo "$body" | jq -r '.os.hostname // empty' 2>/dev/null | sed -E 's/^(echo-[ab]).*/\1/')
  path=$(echo "$body" | jq -r 'if .path then .path + (if (.query|length)>0 then "?" + (.query|to_entries|map("\(.key)=\(.value)")|join("&")) else "" end) else empty end' 2>/dev/null)
  echo "${st:--}|${loc:--}|${acao:--}|${app:--}|${path:--}"
}

# warm up: wait until the gateway answers the basic host
for i in $(seq 1 30); do [ "$(ask "$GW_URL" basic.lab GET / - - | cut -d'|' -f1)" = 200 ] && break; sleep 4; done

compare() {  # compare <label> <case filter>
  local label=$1 only=$2 n=0 same=0
  printf 'case\tmethod\tpath\theaders\tnginx\tgateway\tsame\n' > "$OUT/$label.tsv"
  while IFS=$'\t' read -r c host m p h1 h2; do
    [ "$c" = case ] && continue; [ -n "$only" ] && [ "$c" != "$only" ] && continue
    n=$((n+1))
    a=$(ask "$NG_URL" "$host" "$m" "$p" "$h1" "$h2"); b=$(ask "$GW_URL" "$host" "$m" "$p" "$h1" "$h2")
    s=0; [ "$a" = "$b" ] && s=1 && same=$((same+1))
    hd=$( [ "$h1" != - ] && echo -n "$h1"; [ "$h2" != - ] && echo -n "; $h2")
    printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$c" "$m" "$p" "${hd:--}" "$a" "$b" "$s" >> "$OUT/$label.tsv"
    echo; echo "== $label: $c $m $p ${hd}"
    echo "   ingress-nginx: $a"
    echo "   gateway:       $b   $([ $s = 1 ] && echo SAME || echo DIFFERENT)"
    echo "HERO_MEASURE: same[$label:$c:$m $p${hd:+ $hd}]=$s"
  done < requests.tsv
  echo; echo "== $label total: $same of $n requests came back the same (status|Location|CORS origin|app|path the app saw)"
  echo "HERO_MEASURE: same_total[$label]=$same"; echo "HERO_MEASURE: requests[$label]=$n"
}
compare converted ""

echo; echo "== the fix for the flagged rewrite: Gateway API PathPrefix /api + URLRewrite ReplacePrefixMatch /"
route=$(kubectl -n lab get httproute -o json | jq -r '.items[] | select(.spec.hostnames|index("rewrite.lab")) | .metadata.name' | head -1)
[ -n "$route" ] || fail "no HTTPRoute for rewrite.lab"
kubectl -n lab get httproute "$route" -o json | jq '
  del(.status, .metadata.managedFields, .metadata.resourceVersion, .metadata.uid, .metadata.creationTimestamp, .metadata.generation)
  | .spec.rules |= map(.matches = [{path: {type: "PathPrefix", value: "/api"}}]
      | .filters = ((.filters // []) + [{type: "URLRewrite", urlRewrite: {path: {type: "ReplacePrefixMatch", replacePrefixMatch: "/"}}}]))' \
  > "$OUT/rewrite-fix.json"
jq -c '.spec.rules' "$OUT/rewrite-fix.json" | sed 's/^/   rules: /'
kubectl apply -f "$OUT/rewrite-fix.json" | sed 's/^/   /'
sleep 8
compare fixed rewrite

echo; echo "   finished $(date -u +%FT%TZ)"
