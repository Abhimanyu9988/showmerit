# Official guide, followed exactly: KServe Quickstart + first predictive InferenceService

- Guides: [Quickstart Guide](https://kserve.github.io/website/docs/getting-started/quickstart-guide) and
  [Deploy Your First Predictive Model with InferenceService](https://kserve.github.io/website/docs/getting-started/predictive-first-isvc).
- Read on 24 Dec 2026 from kserve/website main `e4cf273` (21 Dec 2026). The live `/docs/` pages are the 0.21 copies,
  the same blobs as main. Copies in `guide-as-read/`.
- Route: kind, "KServe Only" > "Using Quick Install Script" > Standard mode (KServe v0.21.0), then the sklearn iris
  InferenceService, the ingress steps, inference and the optional load test.
- Not run: Minikube, Knative mode, the `kserve-install.sh` routes, "Deploy Your First LLM" (it asks for a GPU), Real
  DNS (needs your own domain), Magic DNS, the Python client tab.
- `check.sh` runs every command in order and writes each step, its exit code, what the page says and what happened to
  `$OUT/steps.tsv`. Lines marked `[ours]` are waits and helpers that are not in the guide.
- Runs on `lab-kind.yml`, twice, on free GitHub runners. No cloud account, no secrets, no sign-up.

Result: see `evidence/` and the log in the team's tracker.
