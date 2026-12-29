# CVE-2026-145930 (Dirty Wrap) on Amazon Linux 2023 and EKS nodes: versionlock, --releasever and one reboot

AWS fixed Dirty Wrap (CVE-2026-145930, a kernel TLS flaw that allows local privilege escalation) in the Amazon Linux 2023
kernels on 18 Dec 2026: ALAS2023-2026-3660 for `kernel6.12` (fixed build `6.12.120-145.220.amzn2023`), with -3658 for
`kernel` (6.1) and -3661 for `kernel6.18`. The advisory says to run
`dnf update --advisory ALAS2023-2026-3660 --releasever 2023.12.20261218` and that a reboot is required.

Two things decide what happens on a running machine:

- An AL2023 instance stays on the repository version of the AMI it was launched from. A plain `dnf upgrade` only sees that
  version; `--releasever` moves it ([deterministic upgrades](https://docs.aws.amazon.com/linux/al2023/ug/deterministic-upgrades.html)).
- The EKS AL2023 AMI build runs `dnf versionlock 'kernel*'`
  ([install-worker.sh](https://github.com/awslabs/amazon-eks-ami/blob/main/templates/al2023/provisioners/install-worker.sh)),
  so an EKS node's kernel packages are locked at the AMI's build.

This lab measures both, with real dnf and real nodes, and prints every version as dnf, rpm or uname print it.

## What runs

EKS 1.34, two t3.large self-managed nodes on EKS AL2023 AMI release v20261216 and one on the recommended release of the day, public subnets, the same Terraform as the
proven Collector labs (`main.tf`), with the node AMI read from that release's own SSM parameter:

```hcl
data "aws_ssm_parameter" "ami" {
  name = "/aws/service/eks/optimized-ami/1.34/amazon-linux-2023/x86_64/standard/amazon-eks-node-al2023-x86_64-standard-1.34-v20261216/image_id"
}
```

v20261216 was the newest entry in the EKS AMI CHANGELOG on 27 Dec 2026, not the newest release; the CHANGELOG lists its 1.33 to 1.35 AMIs as built from
`al2023-ami-minimal-2023.12.20261215.0-kernel-6.12`, before the fix (`check.sh` reads both live). `reproduce.sh` checks each
node's AMI name for v20261216 before any other step and stops if it differs. It also reads the recommended EKS 1.34 AL2023 AMI
on the day (SSM `.../recommended/image_id`), takes its release tag from its name, and finds the AL2023 version that release is
built on in the CHANGELOG (`rec_al2023_version` in `lib.sh`), so the article can say whether a newer AMI already carries it. The
Splunk OTel Collector chart 0.165.0 with `values.yaml` (host metrics every 10 s).

Standard AL2023 (fresh containers from the official amazonlinux images, `dnf repoquery` of the newest `kernel6.12`):

| Runs | Image | Repository version | Script |
| --- | --- | --- | --- |
| img17-1, img17-2 | `amazonlinux:2023.12.20261217.0` (before the fix) | its own (a plain `dnf upgrade`) | `reproduce.sh` |
| img19-1, img19-2 | `amazonlinux:2023.12.20261219.0` (after it, the control) | its own | `reproduce.sh` |
| img17-latest-1, -2 | `amazonlinux:2023.12.20261217.0` | `--releasever=latest` | `fix.sh` |
| img17-adv-1, -2 | `amazonlinux:2023.12.20261217.0` | `--releasever 2023.12.20261218` (the advisory's) | `fix.sh` |

The containers use the same AL2023 repositories as an EC2 instance from the AL2023 AMI but have no kernel installed, so this is
a repository check: it shows the newest `kernel6.12` that `dnf upgrade` would install, not a running kernel.

EKS AL2023 nodes (node-a and node-b), on the host through `k8s/10-host.yaml` (`nsenter -t 1 -m -u -i -n -p`). Two things can
keep the fix off a node, the AMI's kernel versionlock and the node's repository version, so each is changed alone, then both:

| Step | Lock | Repository version | Command | Script |
| --- | --- | --- | --- | --- |
| plain | on (the AMI's) | the node's own | `dnf -y upgrade kernel6.12` | `reproduce.sh` |
| advisory | on | 2023.12.20261218 | `dnf -y update --advisory ALAS2023-2026-3660 --releasever 2023.12.20261218` | `reproduce.sh` |
| unlocked-plain | off (`dnf versionlock delete 'kernel6.12*'`) | the node's own | `dnf -y upgrade kernel6.12` | `reproduce.sh` |
| unlocked-advisory | off | 2023.12.20261218 | the advisory command | `reproduce.sh` |

A newly installed kernel only runs after a reboot. `fix.sh` puts the lock back at the builds now installed
(`dnf versionlock add kernel6.12`) and reboots the nodes one at a time: drain, `systemctl reboot`, timed until Kubernetes reports the node Ready with a new boot ID
(`.status.nodeInfo.bootID`), uncordon, then `uname -r` read on the host once the host's own boot ID matches. Then the next
node. Kubernetes also shows each node's running kernel (`kubectl get nodes -o wide`, `.status.nodeInfo.kernelVersion`), which
the scripts print.

Splunk Observability Cloud: for each node, the same SignalFlow query, `cpu.utilization` points from the Splunk OTel
Collector agent for that node (`k8s.cluster.name` and `k8s.node.name`, rollup count), over the 120 s before its reboot
command and the 120 s after Ready, plus the first point after Ready at 10 s resolution, read 45 s after the last window ends.
The host dimension's kernel properties as the agent sent them are printed too. Measured, not part of the result line,
because Splunk's lag can change a count.

## Evidence Contract

Every value is printed as `HERO_MEASURE: <id>[<run or node>]=<value>`, under the command output it came from. Flags are 1 when
the version is the fixed build or later (compared with `sort -V` by `is_fixed` in `lib.sh`), else 0.

| id | entities |
| --- | --- |
| `image_newest_kernel_fixed` | img17-1, img17-2, img19-1, img19-2 |
| `image_releasever_kernel_fixed` | img17-latest-1, img17-latest-2, img17-adv-1, img17-adv-2 |
| `node_kernel_locked`, `node_running_fixed_before`, `node_running_fixed_after_reboot`, `node_reboot_to_ready_s` | node-a, node-b |
| `node_installed_fixed` | node-a-plain, node-a-advisory, node-a-unlocked-plain, node-a-unlocked-advisory, and the same for node-b |
| `splunk_points_120s` | node-a-before, node-a-after, node-b-before, node-b-after |
| `splunk_first_point_after_ready_s` | node-a, node-b |
| `new_node_running_fixed` | node-c: a third node started on the EKS image AWS recommends on the day, with no dnf and no extra reboot |
| `agent_host_metrics_interval_s` | agent: the collection interval in the config the Splunk agent really got; the run stops if it is not 10 |
| `recommended_ami_kernel_fixed` | recommended: 1 if the recommended EKS 1.34 AL2023 AMI on the day is built on AL2023 2023.12.20261218 or later (EKS AMI CHANGELOG) |

`reproduce.sh` reports `reproduced` when the img17 runs offer no fixed kernel while the img19 runs do, and both nodes run a
kernel without the fix and the locked plain upgrade installs none; the other three steps are measured, not gated. It stops if
a node is not on AMI release v20261216. `fix.sh` reports `fixed` when every img17 container offers the fixed kernel with
either `--releasever`, and both nodes run it after the reboot.

## Free checks

`check.sh` (GitHub runner, Docker, no secrets) runs `repo.sh` in both images with both modes, and the node steps' dnf commands
in an AL2023 container standing in for a node (kernel 145.219 installed without scriptlets, the AMI's lock, then the same four
steps as the nodes). The rehearsal runs `reproduce.sh` and `fix.sh` on kind: the container steps run for real,
and the node steps (`node.sh`) print that they are skipped, because kind's nodes are not Amazon Linux 2023 and can't be rebooted. On EKS
they always run, and the Evidence Contract needs both nodes' values.

## Limits

- Kernel6.12 only (EKS 1.33 to 1.35 AMIs). The 6.1 and 6.18 kernels have their own advisories; the scripts read the package
  from the node and pick its advisory, but this run uses EKS 1.34.
- Lifting the lock changes a node in place. The EKS way is a node group on a newer AMI; the scripts print the recommended
  AMI on the day beside the pinned one.
- Two nodes, one reboot each: two reboot times, not a distribution.
- No kernel livepatch is tested.
- The standard AL2023 path is a repository check in containers; no EC2 instance from the AL2023 AMI is rebooted.

## Run it yourself

Export `SPLUNK_REALM`, `SPLUNK_ACCESS_TOKEN` and `SPLUNK_API_TOKEN`, then `terraform init && terraform apply` (uses
`providers.tf`), `LAB_NAME=$(terraform output -raw cluster_name) ./reproduce.sh`, `./fix.sh`, `./cleanup.sh`,
`terraform destroy`. The cluster is an EKS control plane and three t3.large nodes (see the AWS pricing pages for your Region).
