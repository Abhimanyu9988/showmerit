# Dirty Wrap (CVE-2026-145930): keep RuntimeDefault and still refuse kernel TLS

Part of the write-up [Dirty Wrap (CVE-2026-145930): Is Your Kubernetes Node Open?](https://showmerit.com/abhimanyu/articles/dirty-wrap-cve-2026-145930-kubernetes-node-check/)

The [profile Microsoft published](../dirty-wrap-seccomp-profile) refuses the call that switches kernel TLS on and allows everything else, so it is looser than
`RuntimeDefault`. [`make_profile.py`](make_profile.py) takes the `RuntimeDefault` a node really uses and adds that one refusal to it:

```bash
# on the node; any container that runs with RuntimeDefault and has no added capabilities (on k3s: sudo k3s crictl)
sudo crictl inspect <container-id> | python3 make_profile.py > runtime-default-no-ktls.json
sudo mkdir -p /var/lib/kubelet/seccomp/profiles
sudo cp runtime-default-no-ktls.json /var/lib/kubelet/seccomp/profiles/
```

A pod then uses it with `type: Localhost` and `localhostProfile: profiles/runtime-default-no-ktls.json`.

Normal calls only, no exploit code, and it doesn't show whether the bug or the kernel fix works.

```bash
THROWAWAY_VM=1 bash check.sh   # only on a VM you will delete: it installs k3s and loads a kernel module
```

## Results, 18 December 2026

[Run 50300218388](https://github.com/Abhimanyu9988/showmerit/actions/runs/50300218388), two separate machines, the same `results.tsv` and the same generated profile on both.
k3s v1.37.4, containerd 2.3.8, Ubuntu 26.04, kernel 7.0.0-1024-azure, `tls` loaded. Run again on 19 December on two more machines, with the same results and the same profile:
[run 50490012966](https://github.com/Abhimanyu9988/showmerit/actions/runs/50490012966).

| Pod | Kernel TLS | io_uring, unshare, add_key, keyctl, userfaultfd | 7 everyday socket options, HTTPS to the internet |
| --- | --- | --- | --- |
| no settings | yes | all reach the kernel | yes |
| `RuntimeDefault` | yes | all refused | yes |
| Microsoft's profile | no, EPERM | only io_uring refused | yes |
| `RuntimeDefault` with the refusal added next to it | **yes** | all refused | yes |
| the profile `make_profile.py` made | no, EPERM | all refused | yes |

- The fourth row is the trap: the pod starts, nothing complains, and kernel TLS still works. `RuntimeDefault` already allows `setsockopt` without a condition. It was the same
  with the refusal's error code set to 1 (EPERM) and to 13 (EACCES). `make_profile.py` takes `setsockopt` off the list and puts it back with a condition.
- A 32-bit Python could use kernel TLS with `RuntimeDefault` and was refused with the new profile. There only io_uring, the socket options and HTTPS were tried as well.
- nginx over HTTPS, Postgres, Redis and a small Node.js server answered with both profiles, without restarts. nginx, told to use kernel TLS, used it with `RuntimeDefault` and not
  with the new profile.

Not tested: AKS, EKS or GKE nodes, CRI-O, ARM64, pods with added capabilities, privileged pods (seccomp doesn't apply to them), and Microsoft's own combined version. The profile is
a copy of what one node uses: make a new one when the container runtime changes.

The evidence files come from the job log. The log cuts the profile off at 20,000 characters, so it was completed with the script, and its SHA-256 is the one the job printed (2b99d9f7...).
