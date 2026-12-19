# The schema inside the bjw-s `common` package fixes charts that only link to it

Helm 4.3.3 and 3.22.2 refuse a chart whose `values.schema.json` is a link to a URL
(`external schema $ref resolution is not supported`). Charts built on the [bjw-s](https://github.com/bjw-s-labs/helm-charts)
`common` library often copied exactly such a one-line file from Git
([issue 722](https://github.com/bjw-s-labs/helm-charts/issues/722)). The published `common` package already has the whole
schema in one file, so after `helm dependency build` it's on your disk:

```bash
tar -xzOf charts/common-5.4.0.tgz common/values.schema.json > new.json && mv new.json values.schema.json
```

Two catches:

- The file belongs to one version of `common`. After you change that version, run `helm dependency update` and then the command again.
- It replaces your whole `values.schema.json`. If yours has rules of its own next to the link, like
  immich 0.13.4 (`immich.txt`), use [`helm-schema-refs.py`](../helm-4-3-3-external-schema-ref-fixes/) instead.

## Run the lab

```bash
bash check.sh
```

Renders only, installs nothing, $0. Needs Linux x86-64, curl and python3. It makes a small chart on `common`, gives it the
one-line schema and then the file from the package, and renders both on Helm 3.22.1, 3.22.2, 4.3.2 and 4.3.3.

## Results, 18 December 2026 (2 runs on 2 runners, the same in both)

GitHub Actions run [50236104145](https://github.com/Abhimanyu9988/showmerit/actions/runs/50236104145), `common` and
`app-template` 5.4.0.

| Schema in the chart | Helm 4.3.2 and 3.22.1 | Helm 4.3.3 and 3.22.2 |
| --- | --- | --- |
| The one-line link | renders | refused |
| The file from the `common` package | not run | renders, same manifest as the link gave on the older Helm |
| The file, with `controllers.main.replicaz=2` | not run | refused: `at '/controllers/main/replicaz': false schema` |
| The link, with the typo and `--skip-schema-validation` | not run | accepted, manifest unchanged |

The packages of `common` 5.2.0, 5.2.1 and 5.3.0 have a full schema with no outside links too (`packages.txt`). They were only
looked into, not rendered with. With a wrong version number the command leaves `values.schema.json` as it was. The
evidence files are copied from the run's log.
