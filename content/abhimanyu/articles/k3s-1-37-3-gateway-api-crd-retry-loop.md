---
title: 'k3s v1.37.3 gateway-api-crd Retry Loop: Patch, .skip or HelmChartConfig'
description: 'k3s v1.37.3 can retry gateway-api-crd every few seconds after an upgrade. v1.37.4 fixes it. Until then a two-line HelmChartConfig held; the patch did not.'
date: '2026-12-18'
linkedin_date: '2026-12-18'
author: Abhimanyu Bajaj
tags:
- k3s
- kubernetes
- gateway-api
- helm
lab_url: https://github.com/Abhimanyu9988/showmerit/tree/main/labs/k3s-1-37-3-gateway-api-crd-retry-loop
evidence_url: https://github.com/Abhimanyu9988/showmerit/tree/main/labs/k3s-1-37-3-gateway-api-crd-retry-loop/evidence
keep_share_image: true
laptop_text: Runs k3s in one Docker container, upgrades it from v1.37.2 to v1.37.3 so the loop starts, tries each way out on a
  copy of that cluster, and deletes everything. Free, no cloud account. Needs Docker, curl and jq on Linux; took about
  41 minutes on a GitHub runner.
linkedin: |-
  k3s v1.37.3 retried one Helm upgrade 63 times in 5 minutes.
  My app kept answering. The server just never got to rest.

  I upgraded a test cluster from v1.37.2. k3s tried to update its own Gateway API CRDs, failed, and started a new pod about every 5 seconds. The server used 1.22 CPU cores while looping and 0.05 once the loop was stopped. Its SQLite file went from 14 MB to 243 MB.

  The cause is two Helm flags that can't go together. v1.37.4 came out on 16 December, and it ended the loop in my lab.

  Can't upgrade yet? The GitHub issues offer three ways out, so I tried each on a copy of the same cluster, then restarted k3s:

  - Patch the chart: stopped, and came back after the restart.
  - .skip file alone: fixed nothing.
  - HelmChartConfig: stopped, and stayed stopped.

  This is the one I'd keep:

  apiVersion: helm.cattle.io/v1
  kind: HelmChartConfig
  metadata:
    name: gateway-api-crd
    namespace: kube-system
  spec:
    forceConflicts: false
    failurePolicy: retry

  Don't leave out failurePolicy. k3s then fills in "reinstall" and uninstalls the chart. My CRDs and my route survived that, because the CRDs carry a "keep" annotation. I'd rather not depend on it.

  And don't trust the quiet. Check that the CRDs are at v1.7.0.

  All cases, config and logs: https://showmerit.com/abhimanyu/articles/k3s-1-37-3-gateway-api-crd-retry-loop/

  Did your v1.37.3 upgrade start this loop too?

  #k3s #Kubernetes #GatewayAPI #Helm #showmerit
---

I upgraded a k3s cluster from v1.37.2 to v1.37.3. My app still answered, and
something in `kube-system` was starting a new pod about every 5 seconds (command shortened):

```text
helm upgrade --take-ownership gateway-api-crd .../gateway-api-crd-1.7.1.tgz --server-side=false --force-conflicts=true
Error: UPGRADE FAILED: invalid client update option(s): forceConflicts enabled when serverSideApply disabled
```

That's k3s trying to update its own copy of the Gateway API CRDs, failing, and trying again, for as long as you let it.

![Headlamp, Secrets in kube-system: sh.helm.release.v1.gateway-api-crd.v93 down to v85, each about five seconds older than the one above it](/abhimanyu/articles/k3s-1-37-3-gateway-api-crd-retry-loop/headlamp-releases.png)

*The lab's own v1.37.3 cluster in Headlamp, 16 Dec 2026. Each `gateway-api-crd` line is one failed try.*

The GitHub issues offer three ways out: patch the chart, add a `.skip` file, or write a HelmChartConfig. I tried each one on a
copy of the same looping cluster, then restarted k3s. One of them didn't survive that.

**TL;DR**
- **Who gets this:** clusters upgraded to k3s **v1.37.3** that have the packaged `gateway-api-crd` chart. Mine came from v1.37.2.
- **The real fix:** k3s [v1.37.4](https://github.com/k3s-io/k3s/releases/tag/v1.37.4%2Bk3s1), out since 16 December. I upgraded a looping cluster to it and the loop ended.
- **What held until you upgrade:** a HelmChartConfig with two lines, `forceConflicts: false` and `failurePolicy: retry`. [Copy it here](#the-fix-i-would-use).
- **What came back:** the patch alone. After a k3s restart the loop was running again.
- **What fixed nothing:** the `.skip` file alone.
- **The scary one:** leaving out `failurePolicy` makes k3s uninstall the chart. My CRDs, Gateways and route survived it, and I'll show why.
- 2 runs on 2 GitHub runners, and the same ways out held in both
  ([run 49883979452](https://github.com/Abhimanyu9988/showmerit/actions/runs/49883979452)).

## Is it an outage?

No. My test app sits behind a Gateway and an HTTPRoute, and it answered with 200 at every check while the loop ran. What it costs is
work nobody asked for:

| Run 1 and run 2 | Looping, about 5 minutes | Same cluster, loop stopped |
| --- | --- | --- |
| New helm tries | 63 and 62 | 0 |
| CPU, the whole k3s server | 1.22 and 1.09 cores | 0.05 and 0.04 cores |
| `state.db` (SQLite) | 14 MB before the upgrade, 243 and 242 MB at the end | didn't shrink while I watched |
| Gateway API CRDs | stuck at v1.6.3 | v1.7.0 |

That's an almost empty one-node cluster. On a real one, [one reporter](https://github.com/k3s-io/k3s/issues/15101) counted about
2,580 failed revisions in six hours.

## Why it fails

k3s v1.37.3 ships this chart with `takeOwnership: true` and `forceConflicts: true`. Taking ownership turns server-side apply
off, and Helm 4.3.1 refuses "force conflicts" without server-side apply.

The script that starts Helm was meant to drop the extra flag. It compares with `==` where it needed `=~`, so the check
[never matches](https://github.com/k3s-io/helm-controller/issues/367). The fix,
[klipper-helm PR 151](https://github.com/k3s-io/klipper-helm/pull/151), is in k3s v1.37.4. I upgraded a looping copy to it: the next
try worked and the loop was over.

## Five ways out, then a restart

| What I did | Loop | After restarting k3s |
| --- | --- | --- |
| `kubectl patch helmchart`, `forceConflicts: false` | stopped | **back**, k3s wrote `true` again |
| `gateway-api-crd.yaml.skip` only | **not fixed** | (I restarted k3s as part of this one) |
| `.skip` file and the patch | stopped | still stopped |
| **HelmChartConfig, both lines** | **stopped** | **still stopped** |
| HelmChartConfig without `failurePolicy` | stopped, by reinstalling the chart | still stopped |

**The patch** changes the live object, and k3s applies its own manifest again when it starts. It's fine to stop the noise tonight.

**The `.skip` file** tells k3s to ignore the manifest from now on. [It doesn't touch](https://docs.k3s.io/installation/packaged-components)
what is already in the cluster, so the release stayed `failed` and the CRDs stayed at v1.6.3. Together with the patch it holds, but you have to remember to
delete the file later, or k3s won't update these CRDs any more.

**The HelmChartConfig** sits next to the packaged chart and overrides it. k3s still writes `forceConflicts: true` on its own object at
every start, and your `false` wins.

One more idea: start k3s with `--disable=gateway-api-crd`. That ended the loop too, by removing the chart. The CRDs stayed,
at v1.6.3, and now nobody updates them but you.

## The fix I would use

Upgrade to v1.37.4 if you can. If that has to wait, this is the one I'd put on the cluster today:

```yaml
apiVersion: helm.cattle.io/v1
kind: HelmChartConfig
metadata:
  name: gateway-api-crd
  namespace: kube-system
spec:
  forceConflicts: false
  failurePolicy: retry
```

```bash
kubectl apply -f gateway-api-crd-config.yaml
```

Already have a HelmChartConfig with this name? Add the two lines to it, because there can only be one.

Then check that the CRDs moved. Don't go by the quiet:

```bash
kubectl get crd gateways.gateway.networking.k8s.io \
  -o jsonpath='{.metadata.annotations.gateway\.networking\.k8s\.io/bundle-version}'
# v1.7.0 means the upgrade went through, v1.6.3 means it didn't
```

I say that because in run 2 of the `.skip` test, the loop was silent after the restart. No new try for 42 seconds, the release still
`failed`, the CRDs still v1.6.3. It
[happened in earlier runs too](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/k3s-1-37-3-gateway-api-crd-retry-loop/evidence/stalled-restart-check.log),
and in one of them a second restart didn't wake it up.

Once you're on v1.37.4 you can delete the HelmChartConfig. I did, and the chart stayed healthy.

## What happens if you leave out failurePolicy?

The API server fills it in for you, with `reinstall`:

```text
$ kubectl -n kube-system get helmchartconfig gateway-api-crd -o jsonpath='{.spec}'
{"failurePolicy":"reinstall","forceConflicts":false}
```

That overrides the chart's own `retry`, so the next job runs `helm uninstall`. [The RKE2 report](https://github.com/k3s-io/helm-controller/issues/367)
warns that a reinstall would delete the CRDs, and deleting a CRD deletes every Gateway and HTTPRoute with it. So I tried it on k3s,
with a live route in the cluster:

```text
+ helm uninstall gateway-api-crd --namespace kube-system --wait
release "gateway-api-crd" uninstalled
+ helm install --take-ownership gateway-api-crd .../gateway-api-crd-1.7.1.tgz ... --server-side=false --force-conflicts=false
STATUS: deployed
```

The CRDs were never deleted. Same UIDs, same creation time, and the app answered all 351 requests in one run and all 365 in the other.
All ten CRDs in this chart carry the annotation `helm.sh/resource-policy: keep`, which tells Helm to leave them behind on uninstall.

![Traefik's dashboard after the reinstall: the shop.example route from the Gateway API is still listed as healthy](/abhimanyu/articles/k3s-1-37-3-gateway-api-crd-retry-loop/traefik-after-reinstall.png)

*Traefik on the same cluster right after the uninstall and reinstall. The first router is my HTTPRoute.*

I'd still write `failurePolicy: retry`. The only thing protecting you here is that annotation, and RKE2 ships its own chart, which I didn't
test. You can check yours before you touch anything:

```bash
kubectl get crd httproutes.gateway.networking.k8s.io -o jsonpath='{.metadata.annotations.helm\.sh/resource-policy}'
```

## A new v1.37.3 install can get it too

A fresh v1.37.3 cluster was fine: the first install worked. Then I applied the HelmChartConfig from
[the k3s docs](https://docs.k3s.io/networking/networking-services) that turns on the experimental CRDs. That means an
upgrade, so it failed with the same error. And with `failurePolicy` filled in as `reinstall`, k3s kept uninstalling and installing the
chart, and the installs failed too. I got 0 experimental CRDs. With the two lines added, all 4 showed up:

```yaml
spec:
  forceConflicts: false
  failurePolicy: retry
  valuesContent: |-
    experimental:
      enabled: true
```

## Why does helm-install-gateway-api-crd keep restarting on k3s?

On v1.37.3 its Helm command has two flags that can't be used together, and the chart is set to retry. Look at the job's log:
"forceConflicts enabled when serverSideApply disabled" is this bug. Move to v1.37.4, or apply the HelmChartConfig above until you can.

## Does the loop break Gateway API routes?

Not in this lab. The app behind the HTTPRoute kept answering. You do stay on the old CRD version until the upgrade goes through.

## Which k3s version fixes the gateway-api-crd loop?

v1.37.4. It has the fixed helper image, and upgrading a looping v1.37.3 cluster to it ended the loop in both runs.

## Run the whole lab

```bash
git clone https://github.com/Abhimanyu9988/showmerit
cd showmerit/labs/k3s-1-37-3-gateway-api-crd-retry-loop
bash check.sh
```

It's one server with SQLite, running in Docker and upgraded from v1.37.2. I didn't test RKE2, embedded etcd or several nodes. The raw
output of both runs is in
[`evidence/`](https://github.com/Abhimanyu9988/showmerit/tree/main/labs/k3s-1-37-3-gateway-api-crd-retry-loop/evidence).
