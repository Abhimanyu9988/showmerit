# Helm 4.3.3 "external schema $ref resolution is not supported": which fix keeps validation on

Helm 4.3.3 and 3.22.2 (advisories published 6 Dec 2026) stopped loading `$ref`s in a chart's `values.schema.json` that point to an http, https or
file address ([Helm blog](https://helm.sh/blog/security-release-v4.3.3-v3.22.2/), GHSA-93vf-7wpc-3qjq). Charts that use
one stop with `external schema $ref resolution is not supported`. This lab tries each way out and checks one thing the
error message doesn't tell you: does Helm still catch a wrong value afterwards?

No cloud account, $0: four Helm binaries from get.helm.sh, three published charts, and Argo CD on a throwaway
[kind](https://kind.sigs.k8s.io/) cluster (Kubernetes 1.34.0).

## Check and fix your own chart

`helm-schema-refs.py` needs only Python 3.12 or newer (standard library).

```bash
python3 helm-schema-refs.py list   mychart-1.2.3.tgz   # or a chart folder; exit 1 if a schema has an external $ref
helm pull <repo>/mychart --version 1.2.3 --untar
python3 helm-schema-refs.py inline mychart/            # copies the definitions in use into the chart, under $defs
helm template test mychart/                            # renders on 4.3.3 and 3.22.2, validation still on
```

`inline` downloads every address the chart's schemas name, once, on your machine. That's the download Helm now refuses to
do by itself, so run it on charts you trust and read the diff. A `$ref` to a file next to
the schema is copied too. It stops with an error on schemas it can't copy safely (`$anchor`, `$dynamicRef`, a file it can't
find). Both commands also read subcharts, as folders or as `charts/*.tgz`; `inline` unpacks those archives into folders.

## Run the lab

```bash
git clone https://github.com/Abhimanyu9988/showmerit
cd showmerit/labs/helm-4-3-3-external-schema-ref-fixes
bash check.sh
```

Needs Docker, kind, kubectl, jq, curl and python3 on Linux amd64. Output goes to `evidence/local/`. The Argo CD part reads `charts/` from this
GitHub repository.

## What it runs

| Part | What |
| --- | --- |
| A | One small nginx chart whose schema takes two rules (`logLevel`, `port`) from another file, written five ways: `remote` (https `$ref`), `sibling` (a file next to the schema), `inlined` (copied under `$defs`, what the script writes), `bundled` (whole file under `$defs` with its `$id` equal to the address in the `$ref`), `bundled-other-id` (same, but the `$id` is a different address). Each on Helm 4.3.2, 4.3.3, 3.22.1 and 3.22.2, with good values, with a typo (`logLevel=verbos`), and with the typo plus `--skip-schema-validation` |
| B | Three published charts named in GitHub issues: immich 0.13.4 (`oci://ghcr.io/immich-app/immich-charts/immich`, rendered with `--set immich.persistence.library.existingClaim=library`), authelia 0.11.23 (`https://charts.authelia.com`), dagster-user-deployments 1.13.31 (`https://dagster-io.github.io/helm`). As released and after `inline`, on the same four Helms, with good values, one wrong value, and the wrong value plus the skip flag. Then: are the manifests the same, does it render with no network, how long does it take |
| C | `remote`, `inlined` and `bundled` as three Argo CD Applications with automated sync. Argo CD 3.6.4 (bundles Helm 4.3.2) is upgraded to 3.6.6 (Helm 4.3.3), then hard-refreshed, then `skipSchemaValidation: true` goes on `remote`, then all three get the typo, then a good value |

## Results (2 runs on 2 runners, the same in both)

GitHub Actions run [49553170060](https://github.com/Abhimanyu9988/showmerit/actions/runs/49553170060). Excerpts of both runs:
`evidence/key-excerpts-check.log`.

**A. The small chart** (3.22.1 gave the same exit codes as 4.3.2, and 3.22.2 the same as 4.3.3)

| Schema | 4.3.2 renders | 4.3.3 renders | 4.3.3 refuses the typo for the right reason |
| --- | --- | --- | --- |
| `remote` | yes | no | no, it stops on the `$ref` |
| `remote` with `--skip-schema-validation` | yes | yes | no, `verbos` is rendered |
| `sibling` | no (looks for `/app-values.json`) | no | no |
| `inlined` | yes | yes | yes |
| `bundled` | yes | yes | yes |
| `bundled-other-id` | yes (it downloads the address) | no | no |

The script fixed `sibling` too, and a parent chart holding `remote` as the packed subchart `charts/web-0.1.0.tgz`: `list`
found the subchart's `$ref`s, Helm 4.3.3 and 3.22.2 refused the parent, and after `inline` both rendered it and refused the typo.

**B. The published charts**

| Chart | External `$ref`s | Released chart, 4.3.2 / 4.3.3 | After `inline`, 4.3.3 | Definitions copied | Schema size |
| --- | --- | --- | --- | --- | --- |
| immich 0.13.4 | 1, which leads to 25 files | renders / refused | renders | 134 | 2,952 to 283,743 bytes |
| authelia 0.11.23 | 7, in 1 file | renders / refused | renders | 13 | 286,110 to 292,446 bytes |
| dagster-user-deployments 1.13.31 | 18, in 1 file | renders / refused | renders | 94 | 25,359 to 157,286 bytes |

- The inlined chart on 4.3.3 rendered the same manifests as the released chart on 4.3.2 (and 3.22.2 the same as 3.22.1),
  for all three. authelia writes new random keys on each render, so those three lines and their checksum are masked first.
- The inlined chart on 4.3.3 refused the wrong value with the same last line as the released chart on 4.3.2.
- immich with `server.controllers.main.replicaz=2` (a typo for `replicas`) and the skip flag: exit 0, and the manifest is
  identical to one without the setting. The typo has no effect and no message.
- With no network (`docker run --network none`), the three released charts failed on 4.3.2 and the three inlined charts
  rendered on 4.3.3.

**C. Argo CD**

| Step | `remote` | `inlined`, `bundled` |
| --- | --- | --- |
| On 3.6.4 | Synced, Healthy | Synced, Healthy |
| Upgraded to 3.6.6, 30 s later | Synced, Healthy | Synced, Healthy |
| After a hard refresh | **Unknown**, Healthy, the pod still running | Synced, Healthy |
| `skipSchemaValidation: true` on `remote` | Synced, Healthy | not changed |
| `logLevel` set to `verbos` on all three | Synced, and the Deployment now has `LOG_LEVEL=verbos` | Unknown with "value must be one of 'debug', 'info', 'warn', 'error'"; the Deployment keeps `info` |
| `logLevel` set to `warn` | Synced, `warn` | Synced, `warn` |

## What this lab does not show

- `helm install` and `helm upgrade` against a cluster with the plain CLI. Part B renders with `helm template`; Argo CD applies part C.
- Other charts. A schema with `$dynamicRef` or named anchors isn't handled by the script; it stops and says so.
- How long Argo CD keeps showing an old result after the upgrade. The lab looked once, 30 s later, then forced a refresh.
- Render times compare the released chart on 4.3.2 with the inlined chart on 4.3.3, so they mix two changes.

## Files

| File | What |
| --- | --- |
| `helm-schema-refs.py` | Lists external `$ref`s, or copies their definitions into the chart |
| `run.sh`, `check.sh` | Every check; cluster in, checks, cluster out |
| `charts/`, `shared/` | The small chart four ways, and the shared rules it points at (the fifth way is made during the run) |
| `screenshots.py` | Screenshots of the lab's own Argo CD page (`SCREENSHOTS=1`) |
| `summarize.sh` | Writes the excerpts from both runs |
| `evidence/run1`, `evidence/run2` | Raw output of both runs |
