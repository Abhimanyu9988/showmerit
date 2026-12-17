# Ingress NGINX to Gateway API with ingress2gateway, compared request by request

Read the write-up: [Ingress NGINX to Gateway API with ingress2gateway 1.2: 17 of 23 Requests Matched, and a One-Rule Fix for Rewrites](https://showmerit.com/abhimanyu/articles/ingress-nginx-to-gateway-api-with-ingress2gateway/)

Ingress NGINX was retired in March 2026, and SIG Network's ingress2gateway converts Ingress objects (with their
`nginx.ingress.kubernetes.io/*` annotations) into Gateway API objects. This lab checks the converted routes by
behaviour, not by YAML: it runs Ingress NGINX and Envoy Gateway side by side in one kind cluster and sends both the
same requests.

What it does:

1. Installs the latest Ingress NGINX controller release, the latest Envoy Gateway release, ingress2gateway (v1.2.0 by
   default, `I2GW_VERSION` to change it) and two echo apps that report the path they received.
2. Applies 8 everyday Ingress setups (`ingresses.yaml`): plain, regex rewrite with a capture group, full-path rewrite,
   permanent redirect, CORS, header canary, app-root and a trailing-slash path.
3. Converts them with `ingress2gateway print --providers=ingress-nginx` (default flags), saves the output and the
   tool's notes, and applies the output unchanged.
4. Sends the 23 requests in `requests.tsv` to both from a pod inside the cluster and compares status, `Location`,
   `Access-Control-Allow-Origin`, which app answered and the path the app saw (`evidence/run*/converted.tsv`).
5. Applies the Gateway API fix for the rewrite the tool flagged (PathPrefix `/api` + URLRewrite `ReplacePrefixMatch /`)
   and sends those requests again (`evidence/run*/fixed.tsv`).

Run it: `bash check.sh`. Needs Docker, kind, kubectl, helm, jq, curl and Go. No cloud account; `KEEP=1` keeps the
cluster. Set `GITHUB_TOKEN` to avoid the anonymous API limit when the script looks up release versions.

Limits: plain HTTP only (the tool says per-host self-signed TLS isn't translated); one Gateway API implementation
(Envoy Gateway); 8 setups, not every annotation the tool supports.
