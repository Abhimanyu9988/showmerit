# k3s v1.37.3 gateway-api-crd retry loop: which way out holds

After an upgrade to k3s v1.37.3, the packaged `gateway-api-crd` chart can fail every few seconds with
`invalid client update option(s): forceConflicts enabled when serverSideApply disabled`
([15097](https://github.com/k3s-io/k3s/issues/15097), [15100](https://github.com/k3s-io/k3s/issues/15100),
[15101](https://github.com/k3s-io/k3s/issues/15101)). This lab makes that loop, then tries each way out on a copy of the same
cluster: does the loop stop, does it stay stopped after a restart, and are the CRDs and a live route still there?

No cloud account, $0. k3s runs in one privileged Docker container (`rancher/k3s`), so your own clusters aren't touched.

## The fix that held, for a cluster you keep

```bash
kubectl apply -f manifests/config-retry.yaml
```

It sets `forceConflicts: false` and `failurePolicy: retry` on the packaged chart. If you use the HelmChartConfig from the k3s
docs for the experimental CRDs, use `manifests/docs-experimental-fixed.yaml` instead: the same config with those two lines.

## Run the lab

```bash
git clone https://github.com/Abhimanyu9988/showmerit
cd showmerit/labs/k3s-1-37-3-gateway-api-crd-retry-loop
bash check.sh
```

Needs Docker, curl and jq on Linux, about 45 minutes and 15 GB of free disk. Output goes to `evidence/local/`.

## What it runs

One cluster is installed on v1.37.2 with Traefik's Gateway API provider on and one app behind its own Gateway and HTTPRoute,
then upgraded to v1.37.3. Its data volumes are copied while k3s is stopped, and each case starts from that copy.

| Case | What |
| --- | --- |
| `loop` | v1.37.3, watched for 5 minutes: failed tries, size of `state.db`, CPU, the app's answer |
| `patch` | `kubectl patch helmchart gateway-api-crd` with `forceConflicts: false`, then a restart of k3s |
| `skip-only` | an empty `gateway-api-crd.yaml.skip` next to the packaged manifest, then a restart |
| `skip-and-patch` | the `.skip` file and the patch, then a restart |
| `config-retry` | a HelmChartConfig with `forceConflicts: false` and `failurePolicy: retry`, then a restart, then v1.37.4-rc3, then the config deleted |
| `config-no-policy` | the same HelmChartConfig without `failurePolicy`, with the app asked for its page all the way through, then a restart |
| `disable` | k3s started with `--disable=gateway-api-crd` |
| `fixed` | the looping cluster upgraded to v1.37.4-rc3 |
| `fresh` | a new cluster installed on v1.37.3, then the docs' HelmChartConfig for the experimental CRDs, then the same with the two lines |

## Results (2 runs on 2 runners; only `skip-only` looked different)

GitHub Actions run [49843911383](https://github.com/Abhimanyu9988/showmerit/actions/runs/49843911383). Excerpts of both runs:
`evidence/key-excerpts-check.log`.

| Case | Loop stopped | Still stopped after a restart | Gateway API CRDs | The app's route |
| --- | --- | --- | --- | --- |
| `patch` | yes | **no**, k3s puts `forceConflicts: true` back | v1.7.0 | there |
| `skip-only` | **not fixed**: went on in run 1, only went quiet in run 2, release `failed` in both | (the restart is part of the case) | v1.6.3 | there |
| `skip-and-patch` | yes | yes | v1.7.0 | there |
| `config-retry` | yes | yes, also on v1.37.4-rc3 and after deleting the config there | v1.7.0 | there |
| `config-no-policy` | yes, by uninstalling and reinstalling the chart | yes | v1.7.0, the same CRD objects | there |
| `disable` | yes | not tried | stay at v1.6.3, no longer managed by the chart | there |
| `fixed` (v1.37.4-rc3) | yes | not tried | v1.7.0 | there |

- The loop: 63 failed tries in 311 s and 52 in 313 s, one every 4.9 and 6.0 s. CPU for the whole k3s container: 1.20 and 1.25 cores while looping, 0.04 and 0.05 on the same cluster once `config-retry` had stopped it.
- `state.db`: 14.5 and 14.2 MB before the upgrade, 243 and 205 MB at the end of the 5-minute watch. It had not shrunk by the end of `config-retry`.
- `config-no-policy`: the API server fills in `failurePolicy: reinstall`, so the job runs `helm uninstall`. The ten CRDs carry
  `helm.sh/resource-policy: keep`, so Helm left them in place: same UID, same creation time, and the GatewayClass, both
  Gateways and the HTTPRoute were still there. The app answered 200 to all 367 and all 383
  requests over the 77 and 81 seconds around it.
- A fresh v1.37.3 install did not loop. After the docs' HelmChartConfig for the experimental CRDs it did: upgrade fails, the
  chart is uninstalled, the install fails too, and so on. No experimental CRD appeared. With the two lines added, all 4 did.

## What this lab does not show

- A cluster upgraded from v1.36 or older, several servers, embedded etcd, agents or RKE2. One server with SQLite only.
- The database after hours in the loop, or after a compaction long after the fix. The longest watch was 5 minutes plus the steps around it.
- A cluster whose Gateway API CRDs came from somewhere else, or don't carry the `keep` annotation.
- The final v1.37.4. It wasn't out on 16 Dec 2026; the lab used v1.37.4-rc3, a release candidate.
- How often a restart only makes the loop go quiet. It happened in `skip-only` in run 2 and in two earlier attempts of this lab: no new
  try after k3s came back, the release still `failed`, the CRDs still v1.6.3. In one of those, the last try had failed while k3s was
  stopping, before Helm wrote a release, and the job still ended as a success (`evidence/stalled-restart-check.log`). When a copy
  starts that way, the lab deletes the job and k3s makes a new one.

## Files

| File | What |
| --- | --- |
| `run.sh`, `check.sh` | Every case; `check.sh` also cleans up |
| `manifests/` | The HelmChartConfigs, and the app behind a Gateway |
| `screenshots.py` | Pictures of the cluster in Headlamp and Traefik's dashboard (`SCREENSHOTS=1`) |
| `summarize.sh` | Writes the excerpts from both runs |
| `evidence/run1`, `evidence/run2` | Raw output of both runs |
| `evidence/sources-check.log` | Quotes from the issues, the k3s docs and the klipper-helm source that the article relies on |
