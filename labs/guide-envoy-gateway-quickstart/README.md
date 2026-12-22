# Envoy Gateway v1.10 quickstart, followed word for word

Guide: https://gateway.envoyproxy.io/v1.10/tasks/quickstart/ (source read 17 Dec 2026, `guide-as-read.md`). Versions come from the page's own shortcodes: v1.10.1.

`check.sh` runs every command in order on a new kind cluster. Lines marked `[ours]` are not in the guide. Evidence goes to `$OUT`.

## What happened
- [First run](https://github.com/Abhimanyu9988/showmerit/actions/runs/49988633664): Helm 4.3.2, plus MetalLB (ours) to try the external-IP tab too.
- [Second run](https://github.com/Abhimanyu9988/showmerit/actions/runs/49989307769): Helm 3.22.2, no MetalLB (`rerun.env`).

Install, wait, example app and curl work in 4 of 4 attempts. The clean-up step says it deletes the Gateway API CRDs; all 21 CRDs (13 Gateway API, 8 Envoy Gateway) are still there a minute later, 4 of 4.
With Helm 3, installing v1.9.5, cleaning up as written and then installing v1.10.1 keeps v1.9.5's schemas for 7 CRDs (2 of 2). With Helm 4 the install updates them (2 of 2).
Logs: `evidence/`.
