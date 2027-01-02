# Ray's RayCluster Quickstart, followed exactly (2 Jan 2027)

Guide: [RayCluster Quickstart](https://docs.ray.io/en/latest/kuberay/getting-started/raycluster-quick-start.html), with the page its Step 2 sends you to ([KubeRay Operator Installation](https://docs.ray.io/en/latest/kuberay/getting-started/operator-installation.html)), the published pages (footer "Ray 2.61.0"), read 2 Jan 2027. Their code blocks, cut from the live HTML by `pre2md.py`, are in `guide-as-read/live/` (HTML kept). The unpublished source on ray-project/ray master `da02640` (31 Dec 2026; `raycluster-quick-start.md` blob `8f22b05`, `operator-installation.md` blob `5886421`) is in `guide-as-read/master-da02640/`: it differs only in chart versions (1.8.0 for 1.7.0) and the Kustomize block. Also copied: the Ray Jobs quickstart (for `pip install "ray[default]"`) and kind's Quick Start (Linux binary).

`check.sh` runs every command block in order on a throwaway kind cluster; lines marked `[ours]` are not in the guide (waits, version reads, a curl for the dashboard instead of a browser, and named fallbacks). Side route: the operator page's Method 2 (Kustomize) on a second cluster.

Run: `lab-kind.yml` with `lab=guide-kuberay-raycluster-quickstart` (two attempts on two runners). No cloud, no secrets.

## Result

Three runs of `lab-kind.yml`, two runners each, all 2 Jan 2027:
- [53257252859](https://github.com/Abhimanyu9988/showmerit/actions/runs/53257252859) and [53257846345](https://github.com/Abhimanyu9988/showmerit/actions/runs/53257846345): the master source (chart 1.8.0), logs in `evidence/first-run/` and `evidence/second-run/`.
- [53258801524](https://github.com/Abhimanyu9988/showmerit/actions/runs/53258801524): the published pages (chart 1.7.0), logs in `evidence/third-run/`. This is the result.

Versions: kind v0.33.0 (kind's page today), kindest/node:v1.26.0, kubectl 1.34.1, Helm v4.3.3, KubeRay operator v1.7.0, rayproject/ray:2.52.0 in the cluster, ray CLI 2.61.0 from `pip install "ray[default]"` (Python 3.14.4), Ubuntu 26.04.1 runner.

**Steps 1 to 4 Method 1 work as written**, 2 of 2: cluster, operator 1/1 Running, RayCluster `ready` after 40-46 s, `ray.cluster_resources()` from the head pod shows `'CPU': 2.0`.

**Step 4 Method 2 stops**, 2 of 2 (and 4 of 4 on the master source): `ray job submit --address http://localhost:8265 -- ...` exits 1 at once with `ray.exceptions.AuthenticationError: Token authentication is enabled on this client, but it has no token or the cluster has token authentication disabled.` What changed: Ray 2.61 (5 Dec 2026) turns token authentication on by default for every cluster and client ([Ray token authentication](https://docs.ray.io/en/latest/ray-security/token-auth.html); `AUTH_MODE` default `"token"` in ray-2.61.0's `ray_config_def.h`, `"disabled"` in ray-2.52.0's). `pip install "ray[default]"` gives a 2.61.0 client; the page's chart runs Ray 2.52.0 with authentication off. How to get past it, both tested 2 of 2 in runs 53257846345 and 53258801524: `RAY_AUTH_MODE=disabled ray job submit ...` (w1), or a ray CLI of the cluster's version, `pip install "ray[default]==2.52.0"` in a Python 3.10 venv (w2). Both jobs then show `SUCCEEDED` in the dashboard's jobs API.

**Step 5**: the dashboard answers (HTTP 200, "Ray Dashboard"); with Method 2 stopped, its jobs list has only Method 1's driver. **Step 6** works.

**Side route, Kustomize (published)**, 2 of 2: `kubectl create -k "github.com/kuberay-project/kuberay/ray-operator/config/default?ref=v1.7.0" -n ray-system` creates the 4 CRDs and cluster-wide RBAC, then refuses the 5 namespaced objects (`the namespace from the provided object "default" does not match the namespace "ray-system"`): the v1.7.0 kustomization sets `namespace: default`. The page's check `kubectl get pods -n ray-system` shows `No resources found`, so there is no operator.
**Master preview (not published)**: master already replaces that block with a kustomization file (`namespace: ray-system`) and `kubectl apply -k`; that gets the operator, but client-side apply refuses the rayclusters, rayjobs and rayservices CRDs (`metadata.annotations: Too long: must have at most 262144 bytes`), 6 of 6 over the three runs. `kubectl apply --server-side -k` (w3, 4 of 4) or `kubectl create -k` (run 53257846345, 2 of 2) with that file gives all four CRDs and the operator.

Things to know: the page's sample outputs are older than chart 1.7.0 (`MEMORY 6Gi` not `3G`; pod names `raycluster-kuberay-head-xxxxx` and `raycluster-kuberay-workergroup-worker-xxxxx`; `'memory': 6442450944.0`). `kubectl exec -it` in a script prints `Unable to use a TTY` and still works. Not tested: a 2.61 cluster with token authentication on (the chart's default image is 2.52.0).

Second reviewer (a fresh Claude agent that didn't write the lab): Method 2 and the published Kustomize stop not refuted; it caught that the first two runs used the unpublished master source, so run 53258801524 follows the published pages.
