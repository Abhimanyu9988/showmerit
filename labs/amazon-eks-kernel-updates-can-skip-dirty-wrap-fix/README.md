# Dirty Wrap (CVE-2026-145930) on Amazon EKS nodes: why dnf says "Nothing to do"

AWS fixed this kernel bug in Amazon Linux 2023 on 18 December 2026 ([ALAS2023-2026-3660](https://alas.aws.amazon.com/AL2023/ALAS2023-2026-3660.html) for `kernel6.12`, fixed build `6.12.120-145.220`). Two things can keep that build off an EKS node: the kernel lock in the EKS image and the package release the image was built with. These two labs change one at a time. No exploit code.

## On real EKS nodes (`eks/`, needs an AWS account, costs money)

EKS 1.34, x86_64. Two nodes on EKS image v20261216, from before the fix, and one on the image AWS recommended on the day, v20261225. `eks/reproduce.sh` runs the dnf steps, `eks/fix.sh` the reboots. The table is what each run printed; the logs are in `evidence/`.

| Step on the two old nodes | Newest kernel6.12 installed after it |
| --- | --- |
| `dnf -y upgrade kernel6.12`, lock on | `145.219`, "Nothing to do" |
| the advisory's command, lock on | `145.219`, "Nothing to do" |
| `dnf -y upgrade kernel6.12`, lock removed | `145.219`, "Nothing to do" |
| the advisory's command, lock removed | `145.220` |
| running kernel before the reboot | `145.219` |
| running kernel after the reboot | `145.220` |

The new node ran `145.220` when it joined; nothing was changed on it.

- The scripts patch first and drain just before the reboot. On a node with real work, drain first.
- `dnf versionlock add kernel6.12` locks the kernel package again, not `-devel` and `-headers`, which the EKS image locks too.
- `recommended_ami_kernel_fixed` prints `null`, because the EKS changelog on GitHub didn't list v20261225 yet. The third node answers it.
- An earlier paid run, 52527912871, isn't used: our helper pod had a 128 MiB memory limit, so the system killed `dnf`. It has 3 GiB now, and a restarted helper pod fails the run.
- `eks/` ran inside our own pipeline, which adds the provider and backend and deletes everything after. `eks/providers.tf` stands in for that.

## In containers (`check.sh`, free, needs Docker on x86_64)

Official `amazonlinux` images from 17 and 19 December, two GitHub machines, the same result on both ([run](https://github.com/Abhimanyu9988/showmerit/actions/runs/52525338603), `evidence/run1` and `evidence/run2`). A package check only: nothing boots. Without the lock, the advisory's command and `--releasever=latest` install the fix on the 17 December image and a plain `dnf upgrade` doesn't. With the lock, none of them does. On the 19 December image a plain `dnf upgrade` installs it, unless the lock is on.

`eks-newest-image.txt` in there says v20261216. That is the newest entry in the changelog on GitHub that day, not the newest image.

## Not tested

Managed node groups, Karpenter, Arm, kernel 6.1 and 6.18, live patching, the exploit.
