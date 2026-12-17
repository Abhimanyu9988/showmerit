# Kubernetes 1.38 upgrade checks: 1.38.0 vs 1.37.4 on kind

Read the write-up: [Kubernetes 1.38 Drops 31 Feature Gates. One Leftover Line Stopped Its Kubelet](https://showmerit.com/abhimanyu/articles/kubernetes-1-38-upgrade-checks-rc-1-vs-1-37/)

A no-cloud lab. Kubernetes 1.38.0 came out on 16 December 2026. This lab runs the same checks on Kubernetes **1.37.4**
and **1.38.0**, on throwaway [kind](https://kind.sigs.k8s.io/) clusters, and records what changes for someone who
upgrades. It first ran on the release candidate, 1.38.0-rc.1, on 13 December; that evidence is kept, and the folder
keeps its name so old links work.

Tested with kind 0.33.0, containerd 2.3.4 inside the kind node, kubectl 1.37.4 and 1.38.0, on GitHub's
`ubuntu-latest` runners (cgroup v2). Both node images are built by `kind build node-image` from the official release
files on dl.k8s.io, and the kubelet, kubeadm and kubectl used are compared with the project's published SHA-256 sums.

## Run it

```bash
git clone https://github.com/Abhimanyu9988/showmerit
cd showmerit/labs/kubernetes-1-38-upgrade-checks-rc-1-vs-1-37
bash check.sh                      # 1.37.4 and 1.38.0
NEW=v1.38.0-rc.1 bash check.sh     # the 13 December run, on the release candidate
```

Needs Docker, curl and jq; kind and both kubectl versions are downloaded into `./bin`. Under 5 minutes on a GitHub
runner (269 s and 265 s). Output goes to `evidence/local/` (`run.log`, `results.tsv` and one raw file per row).

Already on 1.37 and only want to know if your own files set a gate that 1.38.0 no longer knows?

```bash
bash find-removed-gates.sh path/to/your/configs     # kubeadm, kubelet, kind, Terraform, Helm values...
```

It searches for the 31 gate names this lab measured as removed
(`evidence/v1.38.0/run1/gates-removed-apiserver.txt`), prints every line that names one, and exits 1 if it finds any.

## The checks

| # | Check | How |
| --- | --- | --- |
| 1 | Does a cluster come up with kind's defaults? | `kind create cluster` on each version; the kubelet config and kubelet log are saved |
| 2 | Which feature gates are gone, new, or promoted? | `kubernetes_feature_enabled` from kube-apiserver `/metrics` and from the kubelet (`/api/v1/nodes/<node>/proxy/metrics`), compared by name and stage |
| 3 | What does `KUBECTL_REMOTE_COMMAND_WEBSOCKETS=false` (and `KUBECTL_PORT_FORWARD_WEBSOCKETS=false`) still do? | `kubectl exec` and `kubectl port-forward` at `-v=9`, each kubectl against each cluster, with the variable unset and `false`; the request header tells which protocol the client asked for (`Sec-Websocket-Protocol` = WebSocket, `X-Stream-Protocol-Version` = SPDY) |
| 4 | kuberc credential plugin allowlist: `name` vs `command`, `v1beta1` vs `v1` | four kuberc files, each passed to both kubectl versions with `--kuberc`, running `kubectl get ns kube-system` |
| 5 | A webhook rule that names `subjectaccessreviews` | `kubectl apply` of a ValidatingWebhookConfiguration on both clusters, warning saved |
| 6 | Pod-level resources | a two-container Pod with `spec.resources` on both clusters |
| 7 | A gate that 1.38.0 no longer knows, left in the cluster config | the first removed gate from check 2, set to the value it had on 1.37.4, in kind's `featureGates` (kind passes it to every component); one cluster per version |

## Results for 1.38.0 (2 runs on 2 runners, the same in both)

GitHub Actions run [49888269019](https://github.com/Abhimanyu9988/showmerit/actions/runs/49888269019), 16 December 2026.
`results.tsv` is the same in both runs once timings, image sizes and paths are taken out.

- **Binaries:** kubelet, kubeadm and kubectl of both versions match the SHA-256 sums on dl.k8s.io.
- **Default clusters:** both versions came up, node Ready, in 27 to 30 s. The kubelet config written by kind still has
  `cgroupDriver: systemd`; the 1.38.0 kubelet logged "Using cgroup driver setting received from the CRI runtime"
  (`systemd`) and started normally. `LegacyCgroupDriverFallback` is not in either version's gate list.
- **Feature gates:** 254 on 1.37.4, 260 on 1.38.0. **31 removed** (on 1.37.4: 26 GA, 3 deprecated, 2 alpha), 37 added,
  37 changed stage (16 of them to GA). kube-apiserver and kubelet report the same removed list.
- **A leftover gate:** `AggregatedDiscoveryRemoveBetaType: true` (its value on 1.37.4). On 1.37.4 the cluster came up
  (28 and 30 s). On 1.38.0 the kubelet panicked on every start with `unrecognized feature gate:
  AggregatedDiscoveryRemoveBetaType`, and `kubeadm init` failed after 64 s.
- **kubectl WebSocket opt-out:** kubectl 1.37.4 with the variable set to `false` used SPDY; kubectl 1.38.0 with the same
  setting used WebSocket. All 8 exec attempts worked and all 4 port-forwards opened their listener.
- **kuberc:** `v1beta1` files worked on both kubectl versions, with `name` and with `command`. A `v1` file with `command`
  worked on 1.38.0; kubectl 1.37.4 rejected any `v1` file ("no valid preferences found") and exited 1. A `v1` file
  with `name` made 1.38.0 exit 1 (`unknown field "credentialPluginAllowlist[0].name"`, then "empty allowlist entry #1").
- **Webhook rule on subjectaccessreviews:** the same warning on both versions.
- **Pod-level resources:** the Pod was accepted and ran on both, `limits.memory` kept, QoS class Burstable.

**Against the release candidate:** the 13 December run on 1.38.0-rc.1
([49104101547](https://github.com/Abhimanyu9988/showmerit/actions/runs/49104101547)) gave the same results, and the gate
lists are the same files, byte for byte.

## What this lab does not show

- kind is not EKS, AKS or GKE. Managed services set their own feature gates and kubelet config, and ship 1.38 later.
- Only one removed gate was set in check 7. The other 30 were not set one by one.
- The swap change for pod-level resources on `LimitedSwap` nodes was not tested (no swap on the runners).
- The "ACTION REQUIRED" items in the 1.38.0 changelog beyond these checks were not tested.

## Files

| File | What |
| --- | --- |
| `run.sh` | Every check, and what it saves |
| `check.sh` | Runs `run.sh`, then deletes any cluster it left behind |
| `summarize.sh` | Writes `evidence/final-key-excerpts-check.log` (1.38.0) or, with `v1.38.0-rc.1`, `evidence/key-excerpts-check.log` |
| `release-source.sh` | Records what the Kubernetes project publishes about the release: version files, GitHub release, announcement, upgrade notes |
| `find-removed-gates.sh` | Searches your own files for the 31 removed gate names |
| `evidence/v1.38.0/run1`, `run2` | Raw output of both runs on 1.38.0. Files over 30,000 bytes (kubelet, port-forward and one create log) are cut there; `run.log` is whole |
| `evidence/run1`, `evidence/run2` | Raw output of both 13 December runs on 1.38.0-rc.1 |
