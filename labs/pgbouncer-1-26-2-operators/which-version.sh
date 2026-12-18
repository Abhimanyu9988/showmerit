#!/usr/bin/env bash
# Lists every PgBouncer in the cluster with the version the program itself reports. Reads only.
kubectl get pods -A --field-selector=status.phase=Running -o go-template='{{range $p := .items}}{{range .spec.containers}}{{$p.metadata.namespace}} {{$p.metadata.name}} {{.name}} {{.image}}{{"\n"}}{{end}}{{end}}' |
grep -iE 'pgbouncer|pooler' | while read -r ns pod c image; do
  echo "$ns $image $(kubectl -n "$ns" exec "$pod" -c "$c" -- pgbouncer --version </dev/null 2>/dev/null | head -1)"
done | sort -u
