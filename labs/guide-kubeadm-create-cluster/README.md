# Kubernetes 1.38: "Creating a cluster with kubeadm", followed word for word

Guide: https://kubernetes.io/docs/setup/production-environment/tools/kubeadm/install-kubeadm/ and then https://kubernetes.io/docs/setup/production-environment/tools/kubeadm/create-cluster-kubeadm/ (source read 18 Dec 2026, `guide-as-read/`, text CC BY 4.0 by The Kubernetes Authors; the containerd page is Apache 2.0).

`check.sh` runs every command in order on the GitHub runner itself, after removing Docker from it. Throwaway machines only. Lines marked `[ours]` are not in the guide. Evidence goes to `$OUT`.

## What happened (18 Dec 2026, Kubernetes 1.38.0, Ubuntu 26.04.1)
| Run | Install tab | `br_netfilter` loaded first | Result, both machines |
|---|---|---|---|
| [1](https://github.com/Abhimanyu9988/showmerit/actions/runs/50236489799) | Debian-based | no | Flannel 0.28.11 keeps crashing ("Failed to check br_netfilter"), CoreDNS stays at ContainerCreating |
| [2](https://github.com/Abhimanyu9988/showmerit/actions/runs/50238320100) | Debian-based | yes | every step works |
| [3](https://github.com/Abhimanyu9988/showmerit/actions/runs/50238354302) | Without a package manager | yes | every step works |

The guide lets you pick the network add-on and tells you to check what it needs. We picked Flannel, and its README for 0.28.11 says it "requires the br_netfilter module to start". Loading it is our addition (`rerun.env`); the Kubernetes pages we followed don't name the module. Flannel's main branch already changed the crash into a warning ([PR 2647](https://github.com/flannel-io/flannel/pull/2647), merged 10 Dec 2026), not in a release yet on 18 Dec.

With the module on, a pod reached cluster DNS, a Service and another pod 10 out of 10 times on each of the 4 machines (our own check), and `kubeadm reset` followed by a second `kubeadm init` worked too. One node only: joining workers wasn't tested. Logs: `evidence/`.
