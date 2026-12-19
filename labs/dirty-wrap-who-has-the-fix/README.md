# Dirty Wrap (CVE-2026-145930): which systems that run Kubernetes nodes have the fixed kernel?

Part of the write-up [Dirty Wrap (CVE-2026-145930): Is Your Kubernetes Node Open?](https://showmerit.com/abhimanyu/articles/dirty-wrap-cve-2026-145930-kubernetes-node-check/)

Asks the package repositories and the makers' own pages. It only reads: nothing is installed on your machine and there is no exploit code. Needs Docker.

```bash
bash check.sh   # about 5 minutes
```

## Results, 19 December 2026, about 13:20 UTC

[Run 50491642070](https://github.com/Abhimanyu9988/showmerit/actions/runs/50491642070), two machines, the same `results.tsv` on both (SHA-256 `52986644...`). **This changes by the day, so run it again before you rely on it.**

| System | Fixed? | What was read |
| --- | --- | --- |
| Debian 12, 13 | yes | 6.1.195-1, 6.12.122-1 |
| AlmaLinux 8, 9, 10 | yes | the newest kernel's changelog names the CVE |
| Amazon Linux 2023 | yes, since 18 December | 6.1.193-244.422, 6.12.120-145.220, 6.18.65-135.195, in Amazon's advisories ALAS2023-2026-3658, 3660 and 3661 |
| Flatcar stable | yes | 6.12.122 |
| Talos 1.13.14 | yes | Linux 6.18.68 in its release notes |
| Talos 1.14.8 | not yet | Linux 6.18.67 in its release notes |
| Flatcar LTS | not yet | 6.6.160, the fix is in 6.6.165 |
| Ubuntu 22.04, 24.04, 26.04 | not yet | "needed" for linux, -aws, -azure, -gcp and -gke, only 26.04's main kernel is "pending" (7.0.0-58.58) |
| AKS | not yet | its notice still says no node image has the fix |
| Newest EKS AMI, v20261216 | not yet | its notes name Amazon Linux of 15 December as the source, three days before Amazon's advisories |
| Bottlerocket 1.71.0 | not yet | released 7 December, the kernel fixes came out on 14 December; its kernel wasn't read |
| RHEL 8, 9, 10 | listed as affected | Red Hat's CVE data |
| Rocky Linux 8, 9, 10 | not named | the newest kernel's changelog doesn't name the CVE |
| GKE, Container-Optimized OS | not named | the bulletins and the release notes don't name the CVE |

- **The kernel number alone misleads.** Amazon's fixed 6.12.120-145.220 is lower than 6.12.122, where the fix went into Linux itself, and 6.12.120-145.219 isn't in the advisory.
  Ubuntu's 7.0 is higher than 6.18.68 and not fixed. AlmaLinux 10 and Rocky 10 both show 6.12.0-264.28.1.el10_3, and only AlmaLinux's changelog names the CVE.
- **An Amazon Linux container or node is locked to its own release,** so a plain `dnf` in `amazonlinux:2023` showed the kernels without the fix. `--releasever=latest` showed the fixed ones.
- Amazon's changelogs don't name the CVE, only its advisories do. So for Rocky a missing name isn't proof that the fix is missing.

Not tested: whether any of these kernels really stops the bug. No node was started on EKS, AKS or GKE. The evidence files were copied from the job logs.
