# Official guide, followed exactly: Terraform "Get Started - Docker"

HashiCorp's six hands-on tutorials (Install, Build, Change, Destroy, Variables, Outputs), run in order on a fresh
GitHub runner with the Ubuntu/Debian install route. Every command and file comes from the pages' own code blocks
(`guide-as-read/`); anything we add is marked `[ours]` in `check.sh` and in the evidence.

- Run: `OUT=evidence/run1 bash check.sh` (Docker, python3, curl, sudo; no cloud account, no secrets, no sign-up)
- CI: `lab-docker.yml` with `lab=guide-terraform-docker-get-started`, two attempts on separate runners
- Evidence: `evidence/run<n>/steps.tsv` has, for each step, what the guide says next to what happened; `run.log` has everything.

Result: see the run and the log row of 25 Dec 2026.

## Result, 25 Dec 2026 (4 attempts, 2 workflow runs)
Works: every command on all six pages exits 0 and does what the page says (Terraform 1.17.3 from HashiCorp's apt
repository, kreuzwerker/docker 4.2.0 as pinned, Docker 29.4.2, Ubuntu 26.04.1). Things to know, 4 of 4:
- Change page: the diff snippet's context lines show `image = docker_image.nginx.latest` and a `hostname` line that the
  pages' main.tf doesn't have. `latest` is gone since provider v3 (the v2-to-v3 migration guide lists it), so a reader who
  applies the snippet to the whole block gets `Error: Unsupported attribute`. Change only the `external` line, or use
  `docker_image.nginx.image_id`, which validates (C.y).
- Build page: `terraform fmt` prints `main.tf`, though the page says it prints nothing: the page's own block has
  `source = ` not aligned with `version =`. fmt fixes it.
- Example outputs come from older runs: `latest` and `output` on docker_image (4.2.0 shows image_id and repo_digest),
  another signing key ID; Outputs page shows the container replaced when outputs.tf is added (real run: 0 added, only
  output changes); Variables page assumes the container still exists after the Destroy page (real run: 2 to add).
