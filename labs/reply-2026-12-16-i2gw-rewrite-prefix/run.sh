#!/usr/bin/env bash
# Reply check for kubernetes-sigs/ingress2gateway#411: rewrite-target /api/$1 on a regex path, Gateway API on Istio.
# 1. ingress-nginx and Istio side by side. 2. The reporter's HTTPRoute as posted. 3. What ingress2gateway v1.2.0
# prints for that Ingress. 4. PathPrefix / + ReplacePrefixMatch /api. Same requests each time; the echo app reports
# the path it saw.
set -uo pipefail
cd "$(dirname "$0")"
OUT=${OUT:-evidence/local}; mkdir -p "$OUT"
exec > >(tee "$OUT/run.log") 2>&1
I2GW=${I2GW_VERSION:-v1.2.0}; NGINX=${NGINX_TAG:-controller-v1.15.1}; GWAPI=${GWAPI_VERSION:-v1.4.1}
fail() { echo "STOP: $*"; exit 1; }
GOTOOLCHAIN=auto go install "github.com/kubernetes-sigs/ingress2gateway@$I2GW" || fail "go install"
export PATH="$(go env GOPATH)/bin:$PATH"
kubectl apply --server-side -f "https://github.com/kubernetes-sigs/gateway-api/releases/download/$GWAPI/standard-install.yaml" >/dev/null || fail "Gateway API CRDs"
kubectl apply -f "https://raw.githubusercontent.com/kubernetes/ingress-nginx/$NGINX/deploy/static/provider/cloud/deploy.yaml" >/dev/null || fail "ingress-nginx"
kubectl -n ingress-nginx rollout status deploy/ingress-nginx-controller --timeout=240s || fail "ingress-nginx not ready"
# Istio from its official GitHub release (the charts ship inside it)
V=${ISTIO_VERSION:-$(curl -fsSL ${GITHUB_TOKEN:+-H "Authorization: Bearer $GITHUB_TOKEN"} https://api.github.com/repos/istio/istio/releases/latest | jq -r .tag_name)}
T=$(mktemp -d); curl -fsSL "https://github.com/istio/istio/releases/download/$V/istio-$V-linux-amd64.tar.gz" | tar xz -C "$T" || fail "istio download"
"$T/istio-$V/bin/istioctl" install -y --set profile=minimal >/dev/null || fail "istio install"
echo "== versions: ingress-nginx $NGINX | Istio $V | Gateway API $GWAPI | ingress2gateway $I2GW | $(kubectl version 2>/dev/null | grep -i server)"

kubectl apply -f apps.yaml >/dev/null
kubectl -n lab rollout status deploy/echo-a --timeout=180s; kubectl -n lab wait --for=condition=Ready pod/curl --timeout=180s || fail "curl pod"
cat > "$OUT/ingress.yaml" <<'Y'
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  name: app
  namespace: lab
  annotations:
    nginx.ingress.kubernetes.io/use-regex: "true"
    nginx.ingress.kubernetes.io/rewrite-target: /api/$1
spec:
  ingressClassName: nginx
  rules:
    - host: app.lab
      http: { paths: [{ path: /(.*), pathType: ImplementationSpecific, backend: { service: { name: echo-a, port: { number: 80 } } } }] }
Y
for i in 1 2 3 4 5 6; do kubectl apply -f "$OUT/ingress.yaml" && break; sleep 10; done
echo; echo "== ingress2gateway $I2GW on that Ingress"
ingress2gateway print --providers=ingress-nginx --input-file="$OUT/ingress.yaml" -o yaml > "$OUT/converted.yaml" 2> "$OUT/converted-notes.txt"; echo "   exit $?"
sed 's/^/   | /' "$OUT/converted-notes.txt"; sed 's/^/   > /' "$OUT/converted.yaml"

kubectl apply -f - <<'Y'
apiVersion: gateway.networking.k8s.io/v1
kind: Gateway
metadata: { name: lb-gateway, namespace: lab, annotations: { networking.istio.io/service-type: ClusterIP } }
spec:
  gatewayClassName: istio
  listeners: [{ name: http, port: 80, protocol: HTTP }]
Y
kubectl -n lab wait --for=condition=Programmed gateway/lb-gateway --timeout=240s || fail "Gateway not programmed"
NG=http://ingress-nginx-controller.ingress-nginx.svc.cluster.local; GW=http://lb-gateway-istio.lab.svc.cluster.local

# saw <base-url> <path>: status and the path the app saw
saw() { local r; r=$(kubectl -n lab exec curl -- curl -s -m 10 -w '\n%{http_code}' -H 'Host: app.lab' "$1$2" 2>/dev/null)
  echo "$(echo "$r" | tail -1) $(echo "$r" | sed '$d' | jq -r '.http.originalUrl // .originalUrl // .path // "-"' 2>/dev/null)"; }
route() { kubectl apply -f "$1" | sed 's/^/   /'; sleep 10
  kubectl -n lab get httproute app -o json | jq -r '.status.parents[]?.conditions[]? | "   \(.type)=\(.status) \(.reason) \(.message)"'; }
ask() { printf '%s\t%s\t%s\t%s\n' "$1" request ingress-nginx istio
  for p in / /foo/bar /foo/ '/foo?x=1' /api/foo; do a=$(saw $NG "$p"); b=$(saw $GW "$p")
    printf '%s\t%s\t%s\t%s\t%s\n' "$1" "$p" "$a" "$b" "$([ "$a" = "$b" ] && echo same || echo DIFFERENT)" | tee -a "$OUT/results.tsv"; done; }

mk() { cat > "$1" <<Y
apiVersion: gateway.networking.k8s.io/v1
kind: HTTPRoute
metadata: { name: app, namespace: lab }
spec:
  hostnames: [app.lab]
  parentRefs: [{ group: gateway.networking.k8s.io, kind: Gateway, name: lb-gateway }]
  rules:
    - backendRefs: [{ group: "", kind: Service, name: echo-a, port: 80, weight: 1 }]
      filters:
        - type: URLRewrite
          urlRewrite: { path: $2 }
      matches:
        - path: $3
Y
}
echo; echo "== A: the HTTPRoute from the issue"
mk "$OUT/route-issue.yaml" '{ type: ReplaceFullPath, replaceFullPath: /api/$1 }' '{ type: RegularExpression, value: "(?i)/(.*)" }'
route "$OUT/route-issue.yaml"; ask issue
echo; echo "== B: PathPrefix / with ReplacePrefixMatch /api"
mk "$OUT/route-prefix.yaml" '{ type: ReplacePrefixMatch, replacePrefixMatch: /api }' '{ type: PathPrefix, value: / }'
route "$OUT/route-prefix.yaml"; ask prefix
echo; echo "== C: PathPrefix / with ReplacePrefixMatch /api/ (trailing slash)"
mk "$OUT/route-prefix-slash.yaml" '{ type: ReplacePrefixMatch, replacePrefixMatch: /api/ }' '{ type: PathPrefix, value: / }'
route "$OUT/route-prefix-slash.yaml"; ask prefix-slash
echo; echo "== RESULTS"; column -t -s $'\t' "$OUT/results.tsv"
