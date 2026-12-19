# Which Helm is inside each Argo CD release, and does it still open a schema at a URL?

Helm 4.3.3 and 3.22.2 refuse a chart whose `values.schema.json` has a `$ref` to a URL. Argo CD brings its own Helm, so the
Argo CD version decides whether your app still renders.

`check.sh` runs the Helm that is inside each Argo CD image against one small chart written three ways (from
[`helm-4-3-3-external-schema-ref-fixes`](../helm-4-3-3-external-schema-ref-fixes)) and two public charts, immich 0.13.4 and
authelia 0.11.23. Good values, one wrong value, and the wrong value with `--skip-schema-validation`.

```bash
bash check.sh
```

Needs Docker, curl and tar. No cluster, no cloud account.
