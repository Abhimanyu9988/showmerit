---
title: 'Helm 4.3.3 "external schema $ref" Error: Inline, Bundle or Skip Validation'
description: 'Helm 4.3.3 and 3.22.2 refuse charts with an external schema $ref. Copying the schema into the chart fixed 3 public charts and kept value checks on.'
date: '2026-12-17'
linkedin_date: '2026-12-17'
author: Abhimanyu Bajaj
tags:
- helm
- kubernetes
- argocd
- gitops
lab_url: https://github.com/Abhimanyu9988/showmerit/tree/main/labs/helm-4-3-3-external-schema-ref-fixes
evidence_url: https://github.com/Abhimanyu9988/showmerit/tree/main/labs/helm-4-3-3-external-schema-ref-fixes/evidence
keep_share_image: true
laptop_text: Runs four Helm versions against one small chart and three published charts, then upgrades Argo CD from 3.6.4
  to 3.6.6 on a throwaway kind cluster and deletes it. Free, no cloud account. Needs Docker, kind, kubectl, jq, curl and
  python3 on Linux amd64; took about 5 minutes on a GitHub runner.
linkedin: |-
  Helm 4.3.3 refused 3 charts that rendered on 4.3.2.
  Argo CD 3.6.6 bundles it, and one refresh turned my app Unknown.

  Some charts check your values against a schema that lives at a URL. Helm 4.3.3 and 3.22.2 stopped fetching those, for good security reasons. So the chart stops with "external schema $ref resolution is not supported".

  The quick way out is --skip-schema-validation. I tried it with a typo, on the immich chart:

  replicaz: 2

  Helm said nothing. Still 1 replica.

  Then I copied the schema into the chart instead. Same Helm, same typo, and it was refused, like before the update.

  I did that for all three charts: immich, authelia and Dagster's user deployments. They render on 4.3.3 again, with the same manifests they had on 4.3.2. They now render with no network too.

  What I'd do:
  1. Before you move to Argo CD 3.6.6, list the charts that have a remote $ref. The lab has a small Python script for it.
  2. Your own chart: let the same script copy the definitions in.
  3. Someone else's chart: skip validation for that one app, and take the flag out when the fixed chart ships.

  Script, charts and logs: https://showmerit.com/abhimanyu/articles/helm-4-3-3-external-schema-ref-fixes/

  Which of your charts still loads its schema from a URL?

  #Helm #Kubernetes #ArgoCD #GitOps #showmerit
---

I had three small apps on Argo CD 3.6.4, all green. I upgraded Argo CD to 3.6.6 and they were still green. Then I did a hard
refresh, and one of them went to `Unknown`:

```text
Error: values don't meet the specifications of the schema(s) in the following chart(s):
web:
failing loading "https://raw.githubusercontent.com/.../app-values.json": external schema $ref resolution is not supported
```

Nothing was wrong with my values. Argo CD 3.6.6 comes with Helm 4.3.3, and Helm 4.3.3 won't open that URL any more.

![Argo CD 3.6.6 after a hard refresh: the apps "bundled" and "inlined" are Healthy and Synced, the app "remote" is Healthy and Unknown](/abhimanyu/articles/helm-4-3-3-external-schema-ref-fixes/argocd-after-refresh.png)

*The lab's own Argo CD 3.6.6, 15 Dec 2026, right after the refresh. Same chart three times. Only `remote` gets its schema from a URL.*

You can get past the error with one flag, and the flag turns off every check the chart has on your values. So I tried the
other ways out too, on four Helm versions and three charts people are stuck on right now. Copying the schema into the
chart fixed all three, and Helm went back to catching bad values.

**TL;DR**
- **Who gets this:** anyone on Helm **4.3.3** or **3.22.2**, or Argo CD **3.6.6**, with a chart whose `values.schema.json`
  has a `$ref` to another file or a URL.
- **Your chart:** copy the definitions into the schema. [A small script](#fix-it-in-your-chart) does it. Validation stays on.
- **Somebody else's chart:** `--skip-schema-validation` (in Argo CD, `skipSchemaValidation: true`) gets you moving today.
  Take it out when the fixed chart ships.
- **Your schema is only a link to bjw-s `common`:** the whole schema is already in the package Helm downloads, checked for `common` 5.2.0, 5.2.1, 5.3.0 and 5.4.0.
  [One `tar` command](#built-on-bjw-s-common-the-schema-is-already-on-your-disk) puts it in place.
- **What skipping costs:** with the flag on, a typo (`replicaz: 2`) in the immich chart rendered with no message, and the manifest stayed at 1 replica.
- **Moving the file next to the schema doesn't help.** That failed on all four Helm versions, old ones included.
- 2 runs on 2 GitHub runners, the same in both
  ([run 49553170060](https://github.com/Abhimanyu9988/showmerit/actions/runs/49553170060)).

New to this? Here's a one-minute explainer first: **[What is a Helm chart? (YouTube Short)](https://youtube.com/shorts/BgqDbTQELSU)**.

## What changed in Helm

A chart can ship a `values.schema.json`, and Helm checks your values against it before it renders anything. A schema can
also point somewhere else with a `$ref`, say to a shared file of Kubernetes definitions, and Helm used to download it.

That meant a chart could make your machine, or your CI server, open any address or local file it liked. Helm
[closed that](https://helm.sh/blog/security-release-v4.3.3-v3.22.2/) in 4.3.3 and 3.22.2 (GHSA-93vf-7wpc-3qjq, rated Medium). References
inside the same document (`#/...`) still work. There's no setting to bring the old behaviour back, though people are
[asking for one](https://github.com/helm/helm/issues/33046).

It's a fix worth having, and the same two releases close other holes too. So I didn't want "stay on 4.3.2" to be the answer.

## Five ways to write the same schema

One small nginx chart with two rules: `logLevel` must be `debug`, `info`, `warn` or `error`, and `port` must be a real
port. The rules live in a shared file. I wrote the link to that file five ways and gave each one good values, then
`logLevel=verbos`.

| Where the rules are | Helm 4.3.2 | Helm 4.3.3 | Does 4.3.3 catch `verbos`? |
| --- | --- | --- | --- |
| At a URL (`remote`) | renders | **refused** | it never gets that far |
| At a URL, with `--skip-schema-validation` | renders | renders | **no**, it renders `LOG_LEVEL: verbos` |
| In a file next to the schema (`sibling`) | refused | refused | it never gets that far |
| **Copied under `$defs` (`inlined`)** | renders | renders | **yes** |
| **Whole file under `$defs`, with its `$id` (`bundled`)** | renders | renders | **yes** |
| Same, but the `$id` is another address | renders | **refused** | it never gets that far |

Helm 3.22.1 behaved like 4.3.2, and 3.22.2 like 4.3.3.

The `sibling` row surprised me. Helm loads the chart's schema as `file:///values.schema.json`, so a `$ref` to
`app-values.json` looks for `/app-values.json` at the top of your disk. Helm 4.3.2 couldn't find it, and 4.3.3 doesn't look.

The last row is a trap. Bundling leaves your `$ref` lines alone: you paste the whole file in, and Helm matches it by its
`$id`. If that `$id` isn't exactly the address in the `$ref`, 4.3.3 goes looking outside again and stops. Helm 4.3.2
rendered that same chart, so test it on 4.3.3.

## Three charts people are stuck on

I took these from the GitHub issues about this error:
[immich 0.13.4](https://github.com/immich-app/immich-charts/issues/428),
[authelia 0.11.23](https://github.com/authelia/chartrepo/issues/447) and
[dagster-user-deployments 1.13.31](https://github.com/dagster-io/dagster/issues/34556). As released, all three render on
4.3.2 and are refused on 4.3.3. Then I ran my script on a copy of each.

| Chart | External `$ref`s | Definitions copied in | Schema before → after | On 4.3.3 now |
| --- | --- | --- | --- | --- |
| immich 0.13.4 | 1, which leads to 25 files | 134 | 3 KB → 284 KB | renders |
| authelia 0.11.23 | 7, all in 1 file | 13 | 286 KB → 292 KB | renders |
| dagster-user-deployments 1.13.31 | 18, all in 1 file | 94 | 25 KB → 157 KB | renders |

Each fixed chart on 4.3.3 gave me **the same manifests** as the released chart on 4.3.2. (authelia makes new random keys on every render, so I
masked those before comparing.) Each one also refused a wrong value again, with the message that chart gave on 4.3.2:

```text
immich:    - at '/server/controllers/main/replicaz': false schema
authelia:  - at '/pod/autoscaling/behavior': got string, want object
dagster:   - at '/imagePullSecrets/0/name': got number, want string
```

They also render with no network now. I ran them in a container with networking off: the released charts failed on
4.3.2, because they had to fetch the schema, and the fixed ones rendered on 4.3.3.

### What the skip flag let through

I set `server.controllers.main.replicaz=2` on immich. One wrong letter.

- **Helm 4.3.2, released chart:** refused, `at '/server/controllers/main/replicaz': false schema`.
- **Helm 4.3.3, fixed chart:** refused, same message.
- **Helm 4.3.3 with `--skip-schema-validation`:** exit 0, and a manifest identical to one without the setting. One replica.

## Argo CD: green after the upgrade isn't the whole story

Thirty seconds after I moved Argo CD from 3.6.4 to 3.6.6, all three apps still said Synced. The `remote` one broke when I forced Argo CD to render it again.
[One homelab report](https://github.com/ned-si/homelab/issues/2474) tells the same story: the app went `Unknown` after a
pod restart emptied the cache. So refresh your apps while you're still looking at the upgrade.

![Argo CD conditions for the app "remote": ComparisonError, external schema $ref resolution is not supported](/abhimanyu/articles/helm-4-3-3-external-schema-ref-fixes/argocd-ref-error.png)

*The condition on `remote`. Its pod kept running the whole time; Argo CD just couldn't compare or update the app.*

`skipSchemaValidation: true` brought it back to Synced. Then I set `logLevel` to `verbos` on all three apps, with
automated sync on:

| App | Argo CD said | `LOG_LEVEL` in the cluster |
| --- | --- | --- |
| `remote`, with skip | Synced, Healthy | **`verbos`** |
| `inlined` | Unknown, "value must be one of 'debug', 'info', 'warn', 'error'" | `info`, as before |
| `bundled` | Unknown, the same message | `info`, as before |

![Argo CD conditions for the app "inlined": ComparisonError, at /logLevel, value must be one of debug, info, warn, error](/abhimanyu/articles/helm-4-3-3-external-schema-ref-fixes/argocd-typo-refused.png)

*The kind of error you want: it names the field and lists what's allowed.*

## Fix it in your chart

The script is one Python file with nothing to install (Python 3.12 or newer):
[`helm-schema-refs.py`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/helm-4-3-3-external-schema-ref-fixes/helm-schema-refs.py).

```bash
curl -fsSLO https://raw.githubusercontent.com/Abhimanyu9988/showmerit/main/labs/helm-4-3-3-external-schema-ref-fixes/helm-schema-refs.py

# is this chart affected? (exit 1 means yes; packed subcharts are checked too)
helm pull oci://ghcr.io/immich-app/immich-charts/immich --version 0.13.4
python3 helm-schema-refs.py list immich-0.13.4.tgz

# copy the definitions in, then render with validation on
tar -xzf immich-0.13.4.tgz
python3 helm-schema-refs.py inline immich/
helm template immich immich/ --set immich.persistence.library.existingClaim=library
```

`list` is the one to run over your charts before you update Helm or Argo CD.

`inline` downloads the addresses the chart names, once, on your machine. That's the download Helm now won't do by itself, so
run it on charts you trust and read the diff before you commit it. From then on the rules are a copy: when the shared
file changes, run it again on the original chart.

It also copies from a file next to the schema, which is how I fixed the `sibling` chart. If a schema uses `$anchor` or
`$dynamicRef`, it stops and tells you instead of guessing.

### Built on bjw-s `common`? The schema is already on your disk

*Added 18 December 2026.* Is your `values.schema.json` one line, a link to the [bjw-s `common` library](https://github.com/bjw-s-labs/helm-charts)'s
schema on GitHub? [Somebody asked the library's authors](https://github.com/bjw-s-labs/helm-charts/issues/722) what to do with those charts now.
You don't need the script above. Helm already downloads the `common` package, and the whole schema is in it. I checked
5.2.0, 5.2.1, 5.3.0 and 5.4.0. My lab found no `common` package for the older versions I tried (5.1.0, 5.0.0 and 4.6.2), so those aren't checked.

This replaces your schema file, so only do it if the link is all you have in there:

```bash
helm dependency build mychart/
cd mychart
ls charts/        # shows your version of common: use it instead of 5.4.0 below
tar -xzOf charts/common-5.4.0.tgz common/values.schema.json > new.json && mv new.json values.schema.json
```

My small test chart rendered again on Helm 4.3.3 and 3.22.2, with the same manifest as before those updates, and the
`replicaz` typo was refused again ([lab](https://github.com/Abhimanyu9988/showmerit/tree/main/labs/helm-bjw-s-common-schema-from-package),
[run](https://github.com/Abhimanyu9988/showmerit/actions/runs/50236104145)). The copied file
has no outside links left.

Moving to a newer `common` later? Change its version in `Chart.yaml`, run `helm dependency update` in the chart's folder, then the
`tar` line with the new number. The schema changes with the library.

immich is different. Its schema has the link and its own rules in one file, so that one needs the script.

### You can't change the chart

Skip validation for that one app and leave yourself a note:

```yaml
spec:
  source:
    helm:
      skipSchemaValidation: true   # remove when the chart ships its schema inside
```

## What does "external schema $ref resolution is not supported" mean in Helm?

The chart's `values.schema.json` points to a schema at a URL or in another file, and Helm 4.3.3 and 3.22.2 don't load those any
more. Your values may be fine. Copy the referenced definitions into the chart's schema, or skip validation until
the chart's author does.

## Does Argo CD 3.6.6 use Helm 4.3.3?

Yes. In this lab the 3.6.6 repo server reported Helm 4.3.3, and 3.6.4 reported 4.3.2. After the upgrade, hard-refresh your
apps to find the ones that no longer render.

## Is --skip-schema-validation safe to leave on?

It turns off all the chart's value checks, so a typo can go through without a word. In this lab it deployed
`LOG_LEVEL=verbos` through Argo CD. Use it for the one chart that needs it, and take it out once that chart is fixed.

## Run the whole lab

```bash
git clone https://github.com/Abhimanyu9988/showmerit
cd showmerit/labs/helm-4-3-3-external-schema-ref-fixes
bash check.sh
```

About 5 minutes on a GitHub runner, no cloud account. The charts were rendered with `helm template` and the small one was
deployed through Argo CD; I didn't install the three public charts. The raw output of both runs is in
[`evidence/`](https://github.com/Abhimanyu9988/showmerit/tree/main/labs/helm-4-3-3-external-schema-ref-fixes/evidence).
