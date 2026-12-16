# Reply check: kubernetes-sigs/ingress2gateway#411

The issue's HTTPRoute (`replaceFullPath: /api/$1` on a regex match) on Istio, next to ingress-nginx with the matching
Ingress, what ingress2gateway v1.2.0 prints for it, and a `PathPrefix` + `ReplacePrefixMatch` version.
`bash check.sh` makes and deletes its own kind cluster.
