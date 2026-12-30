# Official guide, followed word for word: Linkerd Getting Started

Guide: https://linkerd.io/docs/getting-started/ (read 30 Dec 2026; the live page shows `LINKERD2_VERSION=edge-26.12.5`)
and the page its Step 2 sends you to, https://linkerd.io/docs/features/gateway-api/ (read 30 Dec 2026).
Source: linkerd/website main a3ad34f (21 Dec 2026), `linkerd.io/content/2-edge/getting-started/_index.md` blob d58ccee
(last changed 25 Jun 2026, #2135) and `linkerd.io/content/2-edge/features/gateway-api.md` blob f8a26d3 (last changed
14 Dec 2026, #2179, which moved the Gateway API install to v1.6.3). Copies in `guide-as-read/`; the live pages show the same commands.

What it does: on a throwaway kind cluster, installs the edge CLI, checks for the Gateway API and installs it, runs
`linkerd check --pre`, installs the CRDs and the control plane, `linkerd check`, installs Emojivoto, port-forwards it,
meshes it with `linkerd inject`, `linkerd check --proxy`, installs viz, `linkerd check`, and opens `linkerd viz dashboard`.
`blocks.py` cuts the 17 commands from the two source files (15 + 2) and fills in the edge version the live page shows;
each runs as written. Everything marked `[ours]` in `check.sh` is not in the guide: the cluster, a 300 s cap per command,
running the port-forward and the dashboard in the background, curl in place of a browser, and the clean-up.

Run: `OUT=evidence/local bash check.sh` (needs Docker, kind, kubectl, curl, Python 3; on CI, `lab-kind.yml` runs it twice).
No cloud account, no secrets.

## Result, 30 Dec 2026: works, all 17 commands, 2 of 2

Run: https://github.com/Abhimanyu9988/showmerit/actions/runs/52690309316 (two runners, `evidence/run1`, `evidence/run2`).
Linkerd edge-26.12.5 (CLI and control plane); Gateway API v1.6.3; kind 0.30.0, Kubernetes 1.34.0 (the 2.20 table says
1.31 to 1.35), kubectl 1.34.1, Ubuntu 26.04.1, 4 CPUs. Under 4 minutes per run, cluster included (05:54:37 to 05:58:22 UTC on both runners).

2 of 2, every command as the page says:
- `kubectl version` shows Client and Server Version; the install script downloads `linkerd2-cli-edge-26.12.5`; `linkerd version` prints "Client version: edge-26.12.5" and "Server version: unavailable".
- Gateway API page: the check returns "NotFound" on a fresh kind cluster, as the page says; the v1.6.3 install creates the CRDs; the check then returns `v1.6.3`, inside the page's 2.20 range (1.2.1 to 1.6.3).
- `linkerd check --pre`, `linkerd check` (twice) and `linkerd -n emojivoto check --proxy` all end "Status check results are √".
- Emojivoto: `GET /` through the port-forward is 200 ("Emoji Vote"); after `linkerd inject`, every new pod is 2/2 and the same port-forward still answers 200 (the old pods were still Terminating).
- `linkerd viz dashboard &` prints `http://localhost:50750`; it answers 200 ("Linkerd"). It can't open a browser on a runner (xdg-open), which is expected there.
- The page's "extra credit": `linkerd viz stat deploy -n emojivoto` [ours] shows the partial failure it hints at: voting 87.18% / 85.90% and web 92.75% success, emoji and vote-bot 100%.

Not checked as the page means it: the donut vote "404 page" is a click in the browser. Our curl of `/api/vote?choice=:doughnut:` [ours] gave 500 in run 1 and no answer in 10 s in run 2, so that line says nothing about the page.
