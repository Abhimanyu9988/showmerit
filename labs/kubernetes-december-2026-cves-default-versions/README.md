# A new Kubernetes cluster ten days after CVE-2026-126533 and CVE-2026-124275: who gives you a fixed version?

`bash check.sh` creates a cluster with seven tools, the way each project's quick start says, and reads which Kubernetes
came up. Then it tries the commands that should give a fixed one. Versions and settings only, nothing here triggers
either bug. It installs and removes system services, so run it on a throwaway Ubuntu VM. No account, $0, about 15 minutes.

Result of 18 December 2026, two separate runners, every row the same:
https://github.com/Abhimanyu9988/showmerit/actions/runs/50398847852

**The bugs, from the project's own issues** ([126533](https://github.com/kubernetes/kubernetes/issues/144790),
[124275](https://github.com/kubernetes/kubernetes/issues/144789)), both rated High: someone who may create objects and
control a Service, Pod or Node can get the garbage collector's token, which can read every Secret; someone who may
create CustomResourceDefinitions can run code as the API server. Both need a login. Fixed in 1.37.4, 1.36.8 and 1.35.12.

| Plain install | Kubernetes you get | API server built | |
|---|---|---|---|
| kind 0.33.0 | 1.37.0 | 26 Aug | affected |
| minikube 1.39.0, also with `--kubernetes-version=latest` | 1.37.0 | 26 Aug | affected |
| k3d 5.9.0 | 1.35.5 | 20 May | affected |
| MicroK8s, `snap install microk8s --classic` | 1.35.6 | 22 Jun | affected |
| k3s, `get.k3s.io` | 1.37.4 | | fixed |
| RKE2, `get.rke2.io` | 1.37.4 | | fixed |
| k0s, `get.k0s.sh` | 1.37.4 | | fixed |

**Commands that gave 1.37.4, tested:**

| Tool | Command |
|---|---|
| kind | `kind build node-image v1.37.4 --image my-node:v1.37.4`, then `kind create cluster --image my-node:v1.37.4`. There is no `kindest/node:v1.37.4`, `v1.36.8` or `v1.35.12` on Docker Hub |
| minikube | `minikube start --kubernetes-version=v1.37.4`. This also upgraded an existing 1.36.7 cluster; a plain `minikube start` left it on 1.36.7 |
| k3d | `k3d cluster create --image rancher/k3s:v1.37.4-k3s1` |
| MicroK8s, new | `snap install microk8s --classic --channel=1.37/stable` |
| MicroK8s, existing 1.35 | `snap refresh microk8s` finds no update, and 1.36/stable has 1.36.2, also affected. It took `--channel=1.36/stable` and then `--channel=1.37/stable` |

**Is 1.38.0 fixed?** The issues name master, 1.37.4, 1.36.8 and 1.35.12, not 1.38.0. Both fixes' merge commits are in
the v1.38.0 tag and their lines are in its source, so yes.

**The stopgap policy was corrected.** On 10 December the Kubernetes issue changed `resources: ["*"]` to `["*/*"]` in
`restrict-ownerreference-names`, because the first version missed subresources. The security mail of 8 December still
shows the old line. Who copied it then should copy it again from the issue.

**Keep it in proportion:** on a laptop cluster that only you log in to, nobody else is there to use these bugs. It
matters where other people or their workloads have an account: a shared dev cluster, a CI cluster, a MicroK8s server.

Not tested: either bug itself, arm64, a MicroK8s cluster with several nodes or with workloads, Docker Desktop, Rancher
Desktop, Talos, or managed clouds. Whether MicroK8s added the fix without a new version number: its builds are from June,
the fix from December. Run 50396763355 gave the same versions but read the policy wrongly; don't link it.
