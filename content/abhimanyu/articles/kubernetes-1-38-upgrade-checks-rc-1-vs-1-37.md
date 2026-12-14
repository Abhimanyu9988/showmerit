---
title: 'Kubernetes 1.38.0-rc.1 Drops 31 Feature Gates. One Leftover Line Stopped Its Kubelet'
description: Kubernetes 1.38 is planned for 16 December. I ran the release candidate, 1.38.0-rc.1, next to 1.37.4 on kind,
  twice, on two GitHub runners. 31 feature gates are gone (26 of them GA on 1.37.4), and one leftover gate in the
  cluster config made the 1.38 kubelet panic while the same config came up fine on 1.37.4. The kubectl WebSocket
  opt-out is ignored by kubectl 1.38.0-rc.1, kubectl 1.37.4 rejects a v1 kuberc file, and a one-command check finds
  removed gates in your files.
date: '2026-12-13'
linkedin_date: '2026-12-14'
author: Abhimanyu Bajaj
tags:
- kubernetes
- kubectl
- upgrades
- kind
lab_url: https://github.com/Abhimanyu9988/showmerit/tree/main/labs/kubernetes-1-38-upgrade-checks-rc-1-vs-1-37
evidence_url: https://github.com/Abhimanyu9988/showmerit/tree/main/labs/kubernetes-1-38-upgrade-checks-rc-1-vs-1-37/evidence
laptop_text: Builds kind node images for Kubernetes 1.37.4 and 1.38.0-rc.1 from the official release files, runs seven
  upgrade checks on throwaway clusters (feature gates, kubectl exec and port-forward, kuberc, a webhook rule, pod-level
  resources, a leftover gate) and deletes the clusters. Free, no cloud account. Needs Docker, curl and jq; took 282 s on
  a GitHub runner.
linkedin: |-
  Kubernetes 1.38 RC: 31 feature gates are gone.
  I left one in a cluster config. The kubelet wouldn't start.

  1.38 is planned for Wednesday, 16 Dec. I ran the release candidate, 1.38.0-rc.1, next to 1.37.4.

  Same config on 1.37.4: cluster up in 28 seconds.
  On 1.38.0-rc.1: "unrecognized feature gate", and the node never came up.

  26 of the 31 were already GA, the kind of flag that sits in a kubelet config for years after you set it. NodeSwap, InPlacePodVerticalScaling and NFTablesProxyMode are on the list.

  What else I measured, 2 runs on 2 runners, same results:
  → KUBECTL_REMOTE_COMMAND_WEBSOCKETS=false is now ignored. kubectl 1.38.0-rc.1 used WebSockets anyway, and exec still worked.
  → kubectl 1.37.4 rejects a kuberc file written for the new v1 API and exits 1.
  → Pod-level resources are GA in the release candidate. A Pod with pod-wide CPU and memory ran the same on both versions.

  The lab has a one-command check that searches your configs for the 31 gate names before you upgrade.

  https://showmerit.com/abhimanyu/articles/kubernetes-1-38-upgrade-checks-rc-1-vs-1-37/

  Which gate is still sitting in your kubelet config?

  I work at Splunk, part of Cisco. Views are my own.

  #Kubernetes #DevOps #CloudNative #PlatformEngineering #showmerit
---

Kubernetes 1.38 is [planned](https://kubernetes.io/blog/2026/11/23/kubernetes-v1-38-sneak-peek/) for Wednesday, 16 December. The release candidate, **1.38.0-rc.1**, is already out, so I ran
it next to **1.37.4** and checked the changes the release team flagged in its
[v1.38 Sneak Peek](https://kubernetes.io/blog/2026/11/23/kubernetes-v1-38-sneak-peek/). The same checks on both versions
(port-forward only against the 1.38.0-rc.1 cluster), on throwaway kind clusters, twice, on two separate GitHub runners. Both runs gave the same results.

The one that can stop an upgrade: **1.38.0-rc.1 no longer knows 31 feature gates that 1.37.4 knows.** I left one of them
in the cluster config. On 1.37.4 the cluster came up in 28 seconds. On 1.38.0-rc.1 the kubelet panicked on every start
with `unrecognized feature gate`, and the node never came up.

The good news: it's a name you can search for before you upgrade, and the lab has a script that does it.

**TL;DR**
- Tested: Kubernetes **1.37.4** and **1.38.0-rc.1**, kind 0.33.0, containerd 2.3.4, kubectl 1.37.4 and 1.38.0-rc.1,
  cgroup v2. 2 runs on 2 runners ([run 49104101547](https://github.com/Abhimanyu9988/showmerit/actions/runs/49104101547)), the same in both.
- **31 feature gates removed.** On 1.37.4, 26 of them were GA (always on), 3 deprecated, 2 alpha. 37 new gates, and 16
  moved to GA, including `PodLevelResources` and `DRAPartitionableDevices`.
- **One leftover gate** (`AggregatedDiscoveryRemoveBetaType: true`, its own value on 1.37.4): fine on 1.37.4, kubelet
  panic and a failed cluster creation after 64 s on 1.38.0-rc.1.
- **`KUBECTL_REMOTE_COMMAND_WEBSOCKETS=false` is ignored by kubectl 1.38.0-rc.1.** It used WebSockets anyway. Exec worked
  in all 8 combinations I ran, and port-forward opened its listener in all 4.
- **kuberc `v1` is new.** kubectl 1.38.0-rc.1 reads it; kubectl 1.37.4 rejected the whole file and `kubectl get` exited 1.
- **The kubelet still started with `cgroupDriver: systemd` in its config** on the kind node; it took the driver from
  containerd.

New to this? Here's a one-minute explainer first: **[What is a Kubernetes feature gate? (YouTube Short)](https://youtube.com/shorts/VNFA1e0NnKo)**.

## Why it matters

Feature gates are the switches you flip to turn on a new Kubernetes feature early: `--feature-gates=NodeSwap=true` on
a kubelet, a `featureGates:` block in a kubelet config, kubeadm or kind file. When a feature graduates, its gate stays
around for a while, locked on, and then it's deleted: 26 of the 31 removed here were GA on 1.37.4. In this lab,
setting one after that wasn't ignored. It was an error.

That's easy to miss, because the setting has done nothing visible for a long time. Among the 31 gates removed in
1.38.0-rc.1 are `InPlacePodVerticalScaling`, `NodeSwap`, `NFTablesProxyMode`, `DynamicResourceAllocation`,
`SupplementalGroupsPolicy` and `ServiceAccountTokenJTI`. All six were GA and on by default in 1.37.4. The lab set one
removed gate (`AggregatedDiscoveryRemoveBetaType`, deprecated on 1.37.4), and the 1.38.0-rc.1 kubelet panicked on the
unknown name. These six weren't tried one by one, but none of them is in rc.1's gate list either, so the
`find-removed-gates.sh` check below looks for all 31.

## How the lab works

[`check.sh`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/kubernetes-1-38-upgrade-checks-rc-1-vs-1-37/check.sh)
downloads kind 0.33.0 and both kubectl versions, builds a kind node image for each Kubernetes version from the official
release files, and runs
[`run.sh`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/kubernetes-1-38-upgrade-checks-rc-1-vs-1-37/run.sh):

1. A cluster with kind's defaults on each version.
2. The feature gate list of each version, read from `kubernetes_feature_enabled` on kube-apiserver's `/metrics` and on
   the kubelet's, compared by name and stage.
3. `kubectl exec` with the WebSocket opt-out variable unset and set to `false`, each kubectl against each cluster, and
   `kubectl port-forward` the same way with both kubectls against the 1.38.0-rc.1 cluster, logging the request headers.
4. Four kuberc files (`v1beta1` and `v1`, allowlist entries with `name` and with `command`) passed to both kubectl versions.
5. A webhook rule naming `subjectaccessreviews`, and a Pod with pod-level CPU and memory, on both clusters.
6. One gate from the removed list, set to its 1.37.4 value in kind's `featureGates`, on a new cluster of each version.

The whole run took 282 seconds on a GitHub runner. No cloud account.

## What the runs found

### 31 gates are gone, and a leftover one stops the node

Both components agree: kube-apiserver and the kubelet list 254 gates on 1.37.4 and 260 on 1.38.0-rc.1, with the same
31 removed. On 1.37.4 those 31 were:

| Stage on 1.37.4 | Count | Examples |
| --- | --- | --- |
| GA, locked on | 26 | `InPlacePodVerticalScaling`, `NodeSwap`, `NFTablesProxyMode`, `DynamicResourceAllocation`, `JobManagedBy`, `CustomResourceFieldSelectors`, `RecursiveReadOnlyMounts` |
| Deprecated | 3 | `AggregatedDiscoveryRemoveBetaType`, `AllowOverwriteTerminationGracePeriodSeconds`, `WindowsHostNetwork` |
| Alpha, off | 2 | `ControllerManagerReleaseLeaderElectionLockOnExit`, `PodGroupPreemptionPolicy` |

The full list is in [`gates-removed-apiserver.txt`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/kubernetes-1-38-upgrade-checks-rc-1-vs-1-37/evidence/run1/gates-removed-apiserver.txt).

Then I took the first one, `AggregatedDiscoveryRemoveBetaType`, and set it to `true`, the value it already had on
1.37.4, in kind's cluster config. kind passes `featureGates` to every Kubernetes component it starts, the kubelet included.

| Same config, one leftover gate | 1.37.4 | 1.38.0-rc.1 |
| --- | --- | --- |
| Cluster created | yes, 28 s (run 2: 27 s) | no, `kubeadm init` failed; kind gave up after 64 s |
| What the kubelet said | started, node Ready | `panic: ... unrecognized feature gate: AggregatedDiscoveryRemoveBetaType`, on every restart |

On 1.37.4 the gate did nothing new, because that was already its value. On 1.38.0-rc.1 the name itself is unknown, so
the kubelet stops before it does anything else. I set only this one gate; the other 30 weren't tried one by one.

**Before you upgrade,** search your own files for the 31 names. The lab has a script for it:

```bash
bash find-removed-gates.sh path/to/your/configs
```

It prints every line that names a removed gate (in a `featureGates:` block or a `--feature-gates=` flag) and exits 1
if it finds one. 1.38.0-rc.1 doesn't report any of those names, so review each line it finds and remove it before
the upgrade. For the 26 that were GA, the feature was already on by default in 1.37.4. Only
`AggregatedDiscoveryRemoveBetaType` was tested here as a leftover that stops the kubelet.

### The kubectl WebSocket opt-out no longer does anything

According to the [Sneak Peek](https://kubernetes.io/blog/2026/11/23/kubernetes-v1-38-sneak-peek/), WebSocket has been
kubectl's default for exec since 1.30 and for port-forward since 1.31, `KUBECTL_REMOTE_COMMAND_WEBSOCKETS=false` and
`KUBECTL_PORT_FORWARD_WEBSOCKETS=false` were the way back to SPDY, and 1.38 removes both variables. With the variables
unset, both kubectls used WebSocket in this lab. Set to `false`, the request headers show what each client asked for:

| kubectl, variable set to `false` | Against 1.37.4 | Against 1.38.0-rc.1 |
| --- | --- | --- |
| kubectl 1.37.4, exec | SPDY, worked | SPDY, worked |
| kubectl 1.38.0-rc.1, exec | WebSocket, worked | WebSocket, worked |
| kubectl 1.37.4, port-forward | | SPDY, listener up |
| kubectl 1.38.0-rc.1, port-forward | | WebSocket, listener up |

Nothing broke: all 8 exec attempts worked and all 4 port-forwards opened their listener, with and without the variable. If a script sets it to
work around a proxy that doesn't pass WebSocket traffic, kubectl 1.38 won't honor that any more. The
[Sneak Peek](https://kubernetes.io/blog/2026/11/23/kubernetes-v1-38-sneak-peek/) says kubectl falls back to SPDY when
it needs to; I didn't test a proxy that blocks WebSocket.

### A kuberc file written for v1 stops kubectl 1.37

kuberc is kubectl's own preferences file (aliases, default flags, which credential plugins may run). The
[Sneak Peek](https://kubernetes.io/blog/2026/11/23/kubernetes-v1-38-sneak-peek/) says it's graduating to stable with a
new `kubectl.config.k8s.io/v1` API, without the `name` alias. Same four files, both kubectls, `kubectl get ns kube-system`:

| kuberc file | kubectl 1.37.4 | kubectl 1.38.0-rc.1 |
| --- | --- | --- |
| `v1beta1`, allowlist entry with `command` | works | works |
| `v1beta1`, allowlist entry with `name` | works | works |
| `v1`, allowlist entry with `command` | **exit 1**: "no valid preferences found" | works |
| `v1`, allowlist entry with `name` | **exit 1** | **exit 1**: unknown field `name` |

So two things. Change `name:` to `command:` in the allowlist, which works on both API versions. And keep the file on
`v1beta1` until every kubectl that reads it (laptops, CI images) is on 1.38, because kubectl 1.37.4 didn't skip the
`v1` files in this lab: it rejected them and exited 1 without running `kubectl get`.

### The cgroup driver change didn't stop this node

The Sneak Peek lists a breaking change: the 1.38 kubelet takes the cgroup driver from the container runtime, and the
`cgroupDriver` field in its config is deprecated. kind 0.33.0 still writes `cgroupDriver: systemd` into the kubelet
config. On 1.38.0-rc.1 that node came up normally; the kubelet logged "Using cgroup driver setting received from the
CRI runtime" (`systemd`, from containerd 2.3.4). The `LegacyCgroupDriverFallback` gate the Sneak Peek mentions wasn't
in rc.1's gate list. If your nodes run an older container runtime, the final release notes are the place to check.

### Already behaving the same on both

- **Pod-level resources** went from beta to GA. A two-container Pod with `spec.resources` (CPU and memory for the whole
  Pod) was accepted and ran on both versions, memory limit kept (64Mi), QoS class Burstable.
- **Webhooks on authorization reviews:** a webhook rule naming `subjectaccessreviews` got the same warning on both, "is
  excluded from admission webhooks; this rule will have no effect". It already behaves this way on 1.37.4; nothing
  changes for it in 1.38.0-rc.1.

## A five-minute pre-upgrade list

1. Run `find-removed-gates.sh` over your kubelet, kubeadm, kind and infrastructure-as-code files, and delete what it finds.
2. Search scripts and CI for `KUBECTL_REMOTE_COMMAND_WEBSOCKETS` and `KUBECTL_PORT_FORWARD_WEBSOCKETS`. They can go.
3. In kuberc files, change allowlist `name:` to `command:`, and stay on `v1beta1` until every kubectl is 1.38.
4. Read the final 1.38.0 release notes on Wednesday. This lab ran the release candidate.

## What this lab doesn't show

- **The final release.** 1.38.0-rc.1 is a release candidate; 1.38.0 may differ.
- **Managed Kubernetes.** kind isn't EKS, AKS or GKE. They set their own gates and kubelet config, and ship 1.38 later.
- **The other 30 gates one by one,** a WebSocket-blocking proxy, and swap on `LimitedSwap` nodes (no swap on the runners).

## Run it yourself

```bash
git clone https://github.com/Abhimanyu9988/showmerit
cd showmerit/labs/kubernetes-1-38-upgrade-checks-rc-1-vs-1-37
bash check.sh
```

Docker, curl and jq; everything else is downloaded into the lab folder. The raw results of both runs, the gate lists,
the kind configs and the kubelet logs are in
[`evidence/`](https://github.com/Abhimanyu9988/showmerit/tree/main/labs/kubernetes-1-38-upgrade-checks-rc-1-vs-1-37/evidence).
