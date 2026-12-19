# Which Helm is inside each Argo CD release, and does it still open a schema at a URL?

Helm 4.3.3 and 3.22.2 refuse a chart whose `values.schema.json` has a `$ref` to a URL. Argo CD brings its own Helm, so the
Argo CD version decides whether your app still renders.

| Argo CD | Helm inside | Chart with a remote `$ref` (ours, immich 0.13.4, authelia 0.11.23) |
| --- | --- | --- |
| 3.4.16, 3.4.18, 3.4.19 | 3.19.4 | renders |
| 3.5.10, 3.5.12, 3.5.13 | 4.2.1 | renders |
| 3.6.4 | 4.3.2 | renders |
| 3.6.6, 3.6.7, 3.7.0-rc1 | 4.3.3 | refused: `external schema $ref resolution is not supported` |

3.4.17, 3.5.11 and 3.6.5 have no image on quay.io. The same chart with its definitions copied in renders on all ten.

In a running Argo CD, with a hard refresh after every step: 3.5.10 Synced, 3.5.13 Synced, 3.6.7 `Unknown`. The pod kept running.

Plain Helm 4.2.4 and 3.19.5 render the charts too. Argo CD merged those two for its 3.5 and 3.4 branches on 16 December
([31632](https://github.com/argoproj/argo-cd/pull/31632), [31641](https://github.com/argoproj/argo-cd/pull/31641)), after 3.5.13 and 3.4.19 came out.

A Helm that renders these charts still opens the address in the schema, which is what Helm
[closed for safety](https://helm.sh/blog/security-release-v4.3.3-v3.22.2/). The way to keep both is to copy the definitions into the chart:
[`helm-4-3-3-external-schema-ref-fixes`](../helm-4-3-3-external-schema-ref-fixes).

Two GitHub runners on 19 December 2026, all four result tables identical:
[run 50479811329](https://github.com/Abhimanyu9988/showmerit/actions/runs/50479811329). Files are in `evidence/`, copied from the job logs;
the hashes in each `run.log` match.

```bash
bash check.sh
```

Needs Docker, kind, kubectl, jq, curl and tar on Linux amd64, and took about 5 minutes on a GitHub runner. No cloud account.
