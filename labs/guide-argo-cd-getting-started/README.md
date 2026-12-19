# Argo CD "Getting Started", followed exactly

Guide: https://argo-cd.readthedocs.io/en/stable/getting_started/ (read 19 Dec 2026 from the `stable` branch, Argo CD 3.6.7; copies in `guide-as-read/`).

`check.sh` runs the guide's commands word for word on throwaway kind clusters: steps 1 to 7 with port forwarding, step 3's LoadBalancer way, step 4's port-forwarding note, and the `argocd login --core` shortcut. Anything marked `[ours]` is not in the guide: waits, typed answers (`answer.exp`), a second cluster to register, MetalLB in place of a cloud load balancer. The web UI steps are not tested.

No cloud account, no secrets. Passwords are made by the throwaway clusters and masked.
