# Kubernetes 1.38 upgrade checks: 1.38.0-rc.1 vs 1.37.4 on kind

A no-cloud lab. Kubernetes 1.38 is planned for 16 December 2026. This lab runs the same checks on Kubernetes
**1.37.4** and on the release candidate **1.38.0-rc.1**, on throwaway [kind](https://kind.sigs.k8s.io/) clusters, and
records what changes for someone who upgrades. It follows the changes the release team listed in the
[Kubernetes v1.38 Sneak Peek](https://kubernetes.io/blog/2026/11/23/kubernetes-v1-38-sneak-peek/) (23 Nov 2026).

Tested with kind 0.33.0, containerd 2.3.4 inside the kind node, kubectl 1.37.4 and 1.38.0-rc.1, on GitHub's
`ubuntu-latest` runners (cgroup v2). Both node images are built by `kind build node-image` from the official release
files on dl.k8s.io.

## Run it

```bash
git clone https://github.com/Abhimanyu9988/showmerit
cd showmerit/labs/kubernetes-1-38-upgrade-checks-rc-1-vs-1-37
bash check.sh      # builds both node images, runs every check, deletes the clusters
```

Needs Docker, curl and jq; kind and both kubectl versions are downloaded into `./bin`. Under 5 minutes on a GitHub
runner (282 s in both runs; building the two node images took 72 to 80 s of that). Output goes to `evidence/local/` (`run.log`, `results.tsv` and one
raw file per row).

Already on 1.37 and only want to know if your own files set a gate that 1.38.0-rc.1 no longer knows?

```bash
bash find-removed-gates.sh path/to/your/configs     # kubeadm, kubelet, kind, Terraform, Helm values...
```

It searches for the 31 gate names this lab measured as removed (`evidence/run1/gates-removed-apiserver.txt`), prints
every line that names one, and exits 1 if it finds any.

## The checks

| # | Check | How |
| --- | --- | --- |
| 1 | Does a cluster come up with kind's defaults? | `kind create cluster` on each version; the kubelet config and kubelet log are saved |
| 2 | Which feature gates are gone, new, or promoted? | `kubernetes_feature_enabled` from kube-apiserver `/metrics` and from the kubelet (`/api/v1/nodes/<node>/proxy/metrics`), compared by name and stage |
| 3 | What does `KUBECTL_REMOTE_COMMAND_WEBSOCKETS=false` (and `KUBECTL_PORT_FORWARD_WEBSOCKETS=false`) still do? | `kubectl exec` and `kubectl port-forward` at `-v=9`, each kubectl against each cluster, with the variable unset and `false`; the request header tells which protocol the client asked for (`Sec-Websocket-Protocol` = WebSocket, `X-Stream-Protocol-Version` = SPDY) |
| 4 | kuberc credential plugin allowlist: `name` vs `command`, `v1beta1` vs `v1` | four kuberc files, each passed to both kubectl versions with `--kuberc`, running `kubectl get ns kube-system` |
| 5 | A webhook rule that names `subjectaccessreviews` | `kubectl apply` of a ValidatingWebhookConfiguration on both clusters, warning saved |
| 6 | Pod-level resources | a two-container Pod with `spec.resources` on both clusters |
| 7 | A gate that 1.38.0-rc.1 no longer knows, left in the cluster config | the first removed gate from check 2, set to the value it had on 1.37.4, in kind's `featureGates` (kind passes it to every component); one cluster per version |

## Results (2 runs on 2 runners, the same in both)

GitHub Actions run [49104101547](https://github.com/Abhimanyu9988/showmerit/actions/runs/49104101547). Every line of
`evidence/key-excerpts-check.log` is the same in run 1 and run 2 once timings and paths are taken out.

- **Default clusters:** both came up, node Ready, in about 30 s. On 1.38.0-rc.1 the kubelet config written by kind still
  had `cgroupDriver: systemd`; the kubelet logged "Using cgroup driver setting received from the CRI runtime"
  (`systemd`) and started normally. `LegacyCgroupDriverFallback` is not in either version's gate list.
- **Feature gates:** 254 on 1.37.4, 260 on 1.38.0-rc.1. **31 removed** (on 1.37.4: 26 GA, 3 deprecated, 2 alpha),
  37 added, 37 changed stage (16 of them to GA, including `PodLevelResources`, `DRAPartitionableDevices`, `WatchList`,
  `PortForwardWebsockets`). kube-apiserver and kubelet report the same removed list.
- **A leftover gate:** `AggregatedDiscoveryRemoveBetaType: true` (its value on 1.37.4). On 1.37.4 the cluster came up
  (27-28 s). On 1.38.0-rc.1 the kubelet panicked on every start with `unrecognized feature gate:
  AggregatedDiscoveryRemoveBetaType`, and `kubeadm init` failed after 64 s.
- **kubectl WebSocket opt-out:** kubectl 1.37.4 with the variable set to `false` used SPDY against both clusters, and
  it worked. kubectl 1.38.0-rc.1 with the same setting used WebSocket, and it worked. Exec and port-forward succeeded in
  all 12 combinations.
- **kuberc:** `v1beta1` files worked on both kubectl versions, with `name` and with `command`. A `v1` file with `command`
  worked on 1.38.0-rc.1; kubectl 1.37.4 rejected any `v1` file ("no valid preferences found") and exited 1. A `v1` file
  with `name` made 1.38.0-rc.1 exit 1 (`unknown field "credentialPluginAllowlist[0].name"`, then "empty allowlist entry #1").
- **Webhook rule on subjectaccessreviews:** the same warning on both versions ("is excluded from admission webhooks;
  this rule will have no effect"); the gate behind it has been on since 1.37.
- **Pod-level resources:** the Pod was accepted and ran on both, `limits.memory` kept, QoS class Burstable.

## What this lab does not show

- 1.38.0-rc.1 is a release candidate. The final 1.38.0 may differ; read the release notes when it ships.
- kind is not EKS, AKS or GKE. Managed services set their own feature gates and kubelet config, and ship 1.38 later.
- Only one removed gate was set in check 7. The other 30 were not set one by one.
- The swap change for pod-level resources on `LimitedSwap` nodes was not tested (no swap on the runners).

## Files

| File | What |
| --- | --- |
| `run.sh` | Every check, and what it saves |
| `check.sh` | Runs `run.sh`, then deletes any cluster it left behind |
| `summarize.sh` | Writes `evidence/key-excerpts-check.log` and `evidence/runN-check.log` from both runs |
| `find-removed-gates.sh` | Searches your own files for the 31 removed gate names |
| `evidence/run1`, `evidence/run2` | Raw output of both runs (results.tsv, logs, gate lists, kind configs, kubelet configs) |
