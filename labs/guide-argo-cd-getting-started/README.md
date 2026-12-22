# Argo CD "Getting Started", followed exactly

Guide: https://argo-cd.readthedocs.io/en/stable/getting_started/ (read 19 Dec 2026 from the `stable` branch, Argo CD 3.6.7; copies in `guide-as-read/`).

`check.sh` runs the guide's commands word for word on throwaway kind clusters: steps 1 to 7 with port forwarding, step 3's LoadBalancer way, step 4's port-forwarding note, and the `argocd login --core` shortcut. Anything marked `[ours]` is not in the guide: waits, typed answers (`answer.exp`), a second cluster to register, MetalLB in place of a cloud load balancer. The web UI steps are not tested.

No cloud account, no secrets. Passwords are made by the throwaway clusters and masked.

## Result (19 Dec 2026, Argo CD 3.6.7, kind 0.33.0 / Kubernetes 1.37)

- Steps 1 to 7 work in both attempts: with port forwarding, through a LoadBalancer address, and with `argocd login --core`.
- Step 4's note does not get you through `argocd login` (4 of 4 attempts, two runs). With only `--port-forward-namespace argocd`, or `ARGOCD_OPTS` set to it, login without a server address prints its help, and with one it dials that address and fails. Adding `--port-forward` fixes it; after that login, the note's setting was enough for `account update-password`, `app create`, `app get` and `app list`.
- Same symptom reported before: https://github.com/argoproj/argo-cd/issues/5219

Good to know: right after `app create`, the status lines in `app get` were still empty in run 1, so `check.sh` now waits 10 seconds there. `argocd cluster add` worked for a second kind cluster after we gave it an address the first one can reach; for Argo CD's own kind cluster it fails, and the guide says that step is only for external clusters.

Runs: [first, whole guide](https://github.com/Abhimanyu9988/showmerit/actions/runs/50451708114), [second, the note only](https://github.com/Abhimanyu9988/showmerit/actions/runs/50452535504). `rerun.env` selects the second; delete it to run the whole guide.
