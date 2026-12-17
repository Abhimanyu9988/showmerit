---
title: 'k3s v1.37.3 Keeps Retrying gateway-api-crd? Upgrade to v1.37.4'
description: 'After an upgrade to k3s v1.37.3, gateway-api-crd can fail and retry every 5 seconds. v1.37.4 ends it. Can''t upgrade yet? Two lines held through a restart.'
date: '2027-12-31'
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
---

I upgraded a k3s cluster from v1.37.2 to v1.37.3. The app still answered. But something in `kube-system` was starting a new pod about
every 5 seconds, and every one of them died with this (command shortened):

```text
helm upgrade --take-ownership gateway-api-crd .../gateway-api-crd-1.7.1.tgz --server-side=false --force-conflicts=true
Error: UPGRADE FAILED: invalid client update option(s): forceConflicts enabled when serverSideApply disabled
```

That's k3s trying to update its own copy of the Gateway API CRDs. It fails, waits, and tries again, for as long as you let it.

![Headlamp, Secrets in kube-system: sh.helm.release.v1.gateway-api-crd.v93 down to v85, each about five seconds older than the one above it](/abhimanyu/articles/k3s-1-37-3-gateway-api-crd-retry-loop/headlamp-releases.png)

*My test cluster in Headlamp on 16 December. Every `gateway-api-crd` line is one failed try.*

**Upgrade to [k3s v1.37.4](https://github.com/k3s-io/k3s/releases/tag/v1.37.4%2Bk3s1).** It came out on 16 December. I moved a looping cluster
to it, the next try worked, and it was over.

## Can't upgrade today? Two lines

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

If you already have a HelmChartConfig with that name, add the two lines to it. There can only be one. Once you're on v1.37.4 you can
delete it again. I did, and the chart stayed healthy.

Then look at the CRDs, because silence doesn't mean it worked:

```bash
kubectl get crd gateways.gateway.networking.k8s.io \
  -o jsonpath='{.metadata.annotations.gateway\.networking\.k8s\.io/bundle-version}'
```

You want v1.7.0. If it says v1.6.3, nothing was updated. In one run the loop went quiet for 42 seconds after a restart, and the
release was [still failed](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/k3s-1-37-3-gateway-api-crd-retry-loop/evidence/stalled-restart-check.log).

## The patch from the issues comes back

The GitHub issues have other ideas too. I tried each on its own copy of the looping cluster and then restarted k3s:

| What I did | Loop | After a restart |
| --- | --- | --- |
| HelmChartConfig, both lines | stopped | still stopped |
| `kubectl patch helmchart`, `forceConflicts: false` | stopped | **back** |
| `gateway-api-crd.yaml.skip` file only | **not fixed** | (the restart is part of this one) |
| `.skip` file and the patch | stopped | still stopped |
| HelmChartConfig without `failurePolicy` | stopped, by reinstalling the chart | still stopped |

k3s writes its own manifest again every time it starts, so the patch is gone after a restart. Fine for tonight, not for longer.

The `.skip` file only tells k3s to [ignore the manifest from now on](https://docs.k3s.io/installation/packaged-components). What's already in the
cluster stays as it is, failed release included. With the patch on top it holds, but then you have to remember to delete the file, or these
CRDs never get another update.

## Don't leave out failurePolicy

This is the scary one. Skip that line and the API server fills in `reinstall` for you, so the next job starts with
`helm uninstall`. And [a report from RKE2](https://github.com/k3s-io/helm-controller/issues/367) warns that this would delete the CRDs. Every Gateway and
HTTPRoute would go with them.

So I tried it with a live route in the cluster. The CRDs were never deleted, and the app answered every request: 351 of 351 in one run,
365 of 365 in the other.

![Traefik's dashboard after the reinstall: the shop.example route from the Gateway API is still listed as healthy](/abhimanyu/articles/k3s-1-37-3-gateway-api-crd-retry-loop/traefik-after-reinstall.png)

*Traefik right after the uninstall and reinstall. The first router is my HTTPRoute.*

What saved them is one annotation, `helm.sh/resource-policy: keep`, which tells Helm to leave a CRD behind. All ten CRDs in the k3s
chart have it. RKE2 ships its own chart and I didn't test that one. I'd still write `failurePolicy: retry`.

## Does the loop break anything?

Not my routes. The test app sits behind a Gateway and an HTTPRoute, and it answered 200 at every check while the loop ran.

It isn't free, though. This was an almost empty one-node cluster:

| About 5 minutes, run 1 and run 2 | Looping | Stopped |
| --- | --- | --- |
| New Helm tries | 63 and 62 | 0 |
| CPU, whole k3s server | 1.22 and 1.09 cores | 0.05 and 0.04 cores |

The SQLite database went from 14 MB before the upgrade to 243 and 242 MB, and it didn't shrink while I watched.
[Somebody in the issues](https://github.com/k3s-io/k3s/issues/15101) counted about 2,580 failed revisions in six hours.

## Why does helm-install-gateway-api-crd keep restarting?

Its Helm command has two flags that can't go together. k3s v1.37.3 sets both `takeOwnership` and `forceConflicts` on this chart. Taking
ownership switches server-side apply off, and Helm 4.3.1 won't force conflicts without it.

The script that starts Helm was supposed to drop the extra flag. It has `==` where it needed `=~`, so that check
[never matches](https://github.com/k3s-io/helm-controller/issues/367).
[The fix](https://github.com/k3s-io/klipper-helm/pull/151) is in v1.37.4.

A brand new v1.37.3 cluster was fine until I applied the HelmChartConfig from [the k3s docs](https://docs.k3s.io/networking/networking-services) for the
experimental CRDs. That counts as an upgrade, so it failed the same way. Put the same two lines in that file and all 4 experimental CRDs
show up.

## Try it

```bash
git clone https://github.com/Abhimanyu9988/showmerit
cd showmerit/labs/k3s-1-37-3-gateway-api-crd-retry-loop
bash check.sh
```

One k3s server with SQLite, in Docker. No RKE2, no embedded etcd, no second node. The same ways out held
[both times I ran it](https://github.com/Abhimanyu9988/showmerit/actions/runs/49883979452), and all the output is in
[`evidence/`](https://github.com/Abhimanyu9988/showmerit/tree/main/labs/k3s-1-37-3-gateway-api-crd-retry-loop/evidence).
