# Ray's RayCluster Quickstart, followed exactly (2 Jan 2027)

Guide: [RayCluster Quickstart](https://docs.ray.io/en/latest/kuberay/getting-started/raycluster-quick-start.html), with the page its Step 2 sends you to ([KubeRay Operator Installation](https://docs.ray.io/en/latest/kuberay/getting-started/operator-installation.html)), read 2 Jan 2027 from ray-project/ray master `da02640` (31 Dec 2026): `raycluster-quick-start.md` blob `8f22b05`, `operator-installation.md` blob `5886421`. Copies in `guide-as-read/`, with the Ray Jobs quickstart (for `pip install "ray[default]"`) and kind's Quick Start (Linux binary).

`check.sh` runs every command block in order on a throwaway kind cluster; lines marked `[ours]` are not in the guide (waits, version reads, a curl for the dashboard instead of a browser, and named fallbacks). Side route: the operator page's Method 2 (Kustomize) on a second cluster.

Run: `lab-kind.yml` with `lab=guide-kuberay-raycluster-quickstart` (two attempts on two runners). No cloud, no secrets.

## Result

(filled in after the run)
