# Dirty Wrap (CVE-2026-145930): can a seccomp profile keep pods away from kernel TLS?

Part of the write-up [Dirty Wrap (CVE-2026-145930): Is Your Kubernetes Node Open?](https://showmerit.com/abhimanyu/articles/dirty-wrap-cve-2026-145930-kubernetes-node-check/)

[`no-ktls.json`](no-ktls.json) is the profile Microsoft published for AKS in [Azure/AKS issue 6171](https://github.com/Azure/AKS/issues/6171) ("profile v2", read
18 December 2026), under a shorter name. It refuses the call that switches kernel TLS on, and io_uring. The lab loads the `tls` module on a one-node k3s
cluster and asks six pods what they can still do. Normal calls only, no exploit code, and it doesn't show whether the bug or the kernel fix works.

```bash
THROWAWAY_VM=1 bash check.sh   # only on a VM you will delete: it installs k3s and loads a kernel module
```

## Results, 18 December 2026

[Run 50199265800](https://github.com/Abhimanyu9988/showmerit/actions/runs/50199265800), two separate machines, the same `results.tsv` on both except for the line about the network card:

| Pod, with `tls` loaded on the node | Kernel TLS | io_uring | TCP_NODELAY, HTTPS to the internet |
| --- | --- | --- | --- |
| no settings | yes | yes | yes |
| `RuntimeDefault` | yes | no, EPERM | yes |
| the settings of the "restricted" level | yes | no, EPERM | yes |
| the profile | no, EPERM | no, EPERM | yes |
| the profile and the "restricted" settings | no, EPERM | no, EPERM | yes |

- nginx with `ssl_conf_command Options KTLS` used kernel TLS without the profile. With it, HTTPS still worked and kernel TLS wasn't used.
- A pod that names the profile before the file is on the node stops at `CreateContainerError`. It started by itself once the file was there.
- `tls` stayed loaded the whole time. On one of the two machines `mlx5_core`, the Mellanox driver, was loaded at the end too.

Not tested: AKS, EKS or GKE nodes, ARM64, 32-bit programs, privileged pods (seccomp doesn't apply to them), and Microsoft's second version for pods that use
`RuntimeDefault`. This profile allows everything it doesn't name, so it is looser than `RuntimeDefault`. A way to keep both: [`dirty-wrap-runtime-default-no-ktls`](../dirty-wrap-runtime-default-no-ktls).

The evidence files were copied from the job log.
