# Which Helm is inside each Argo CD release, and does it still open a schema at a URL?

Helm 4.3.3 and 3.22.2 refuse a chart whose `values.schema.json` has a `$ref` to a URL. Argo CD brings its own Helm, so the
Argo CD version decides whether your app still renders.

`check.sh` runs the Helm that is inside each Argo CD image against one small chart written three ways (from
[`helm-4-3-3-external-schema-ref-fixes`](../helm-4-3-3-external-schema-ref-fixes)) and two public charts, immich 0.13.4 and
authelia 0.11.23. Good values, one wrong value, and the wrong value with `--skip-schema-validation`.

```bash
bash check.sh
```

It then runs plain Helm 4.2.4 and 3.19.5 on the same charts, and upgrades one Argo CD on a throwaway kind cluster from 3.5.10
to 3.5.13 to 3.6.7, with a hard refresh each time.

Needs Docker, kind, kubectl, jq, curl and tar. No cloud account.
