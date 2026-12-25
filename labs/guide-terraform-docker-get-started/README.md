# Official guide, followed exactly: Terraform "Get Started - Docker"

HashiCorp's six hands-on tutorials (Install, Build, Change, Destroy, Variables, Outputs), run in order on a fresh
GitHub runner with the Ubuntu/Debian install route. Every command and file comes from the pages' own code blocks
(`guide-as-read/`); anything we add is marked `[ours]` in `check.sh` and in the evidence.

- Run: `OUT=evidence/run1 bash check.sh` (Docker, python3, curl, sudo; no cloud account, no secrets, no sign-up)
- CI: `lab-docker.yml` with `lab=guide-terraform-docker-get-started`, two attempts on separate runners
- Evidence: `evidence/run<n>/steps.tsv` has, for each step, what the guide says next to what happened; `run.log` has everything.

Result: see the run and the log row of 25 Dec 2026.
