---
title: 'Amazon EKS Kernel Updates Can Skip the Dirty Wrap Fix'
description: 'EKS nodes from an older image can keep the Dirty Wrap kernel bug while dnf says "Nothing to do". How to check every node and get the fixed kernel.'
read_next: php-8-5-14-critical-fixes-default-docker-image
date: '2026-12-29'
author: Abhimanyu Bajaj
tags:
- aws
- eks
- ec2
- kubernetes
- security
lab_url: https://github.com/Abhimanyu9988/showmerit/tree/main/labs/amazon-eks-kernel-updates-can-skip-dirty-wrap-fix
evidence_url: https://github.com/Abhimanyu9988/showmerit/tree/main/labs/amazon-eks-kernel-updates-can-skip-dirty-wrap-fix/evidence
laptop_text: Starts official Amazon Linux 2023 containers from before and after the fix and tries each dnf command with and without the kernel lock that EKS sets. It checks packages only, boots nothing and has no exploit code. Free, no AWS account. Needs Docker and curl on x86_64; took about 5 minutes on a GitHub runner. The EKS part is in the eks folder and needs an AWS account.
---

`Nothing to do` is what `dnf` told me on two EKS nodes that still had the Dirty Wrap bug. I'd even used the command from AWS's own advisory. The bug, CVE-2026-145930, can give a normal user on the node more rights than they should have and, in some container setups, let them get out to the host.

So don't ask `dnf`. Ask the cluster. This lists the kernel each node is running right now:

```bash
kubectl get nodes -o custom-columns='NAME:.metadata.name,OS:.status.nodeInfo.osImage,KERNEL:.status.nodeInfo.kernelVersion'
```

You want [`6.12.120-145.220`](https://alas.aws.amazon.com/AL2023/ALAS2023-2026-3660.html) or newer on Kubernetes 1.33 to 1.35 with Amazon Linux 2023. Mine were on 1.34 and ended in 219, because I'd started them from v20261216, an image from just before AWS fixed the kernel. Some clusters run kernel 6.1 or 6.18 instead, and there you look for [`6.1.193-244.422`](https://alas.aws.amazon.com/AL2023/ALAS2023-2026-3658.html) or [`6.18.65-135.195`](https://alas.aws.amazon.com/AL2023/ALAS2023-2026-3661.html).

## Swap the node

I'd do this before any patching. A node I started from the image AWS recommended on 29 December, v20261225, was already fixed when it joined.

If AWS manages your node group, [update it to the current image](https://docs.aws.amazon.com/eks/latest/userguide/update-managed-node-group.html) and it drains and removes the old nodes for you. (I haven't run that part, mine were plain EC2 instances I'd joined by hand.) Be careful with just adding a node, though. A group that's still set to v20261216 gives you one more with the old kernel.

## Why it said that

There's a lock, `dnf versionlock`, that holds a package at one version. EKS [puts it on the kernel packages](https://github.com/awslabs/amazon-eks-ami/blob/v20261225/templates/al2023/provisioners/install-worker.sh#L96-L97) when it builds the image, so they stay consistent, and `dnf` respects it without telling you.

I removed the lock and ran a normal upgrade, and got `Nothing to do` again. Amazon Linux 2023 [sticks to the package versions its image was built with](https://docs.aws.amazon.com/linux/al2023/ug/deterministic-upgrades.html) until you name a newer release, and mine wasn't new enough to have the fix. The advisory's command does name one. It just can't get past the lock.

![The log of the first run on one of the old nodes: two times Nothing to do with the lock on, once more with it removed, then the advisory's command installs the new kernel](/abhimanyu/articles/amazon-eks-kernel-updates-can-skip-the-dirty-wrap-fix/dnf-nothing-to-do.png)

## If you can't swap it today

Drain the node, then on the node itself, and only if it's on kernel 6.12:

```bash
sudo dnf versionlock delete 'kernel6.12*'
sudo dnf -y update --advisory ALAS2023-2026-3660 --releasever 2023.12.20261218
sudo dnf versionlock add kernel6.12
sudo reboot
```

The last lock line covers the kernel itself, not its `-devel` and `-headers` packages, which EKS had locked too.

Before the reboot both of mine had the new kernel on disk and were still running the old one, so don't leave that step for later. The fix is only running after it. Mine came back in 36 to 65 seconds. If you watch them in Splunk the CPU line stops for that long and up to 21 seconds more, which is fine. (I work at Splunk, part of Cisco.) Uncordon the node and check it with the `kubectl` line again.

The next node from that old image will need all of this again.

I only did this on x86 and Kubernetes 1.34, with no apps on the nodes, just the lab's own pods, the metrics collector included. I didn't try Arm, Karpenter or live patching, and I didn't run the exploit. It went the same on two clusters: [first](https://github.com/Abhimanyu9988/Abhimanyu9988.github.io/actions/runs/52538470734), [second](https://github.com/Abhimanyu9988/Abhimanyu9988.github.io/actions/runs/52544117047). The [scripts are here](https://github.com/Abhimanyu9988/showmerit/tree/main/labs/amazon-eks-kernel-updates-can-skip-dirty-wrap-fix). Claude helped with the lab and this text.
