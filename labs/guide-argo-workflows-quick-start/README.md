# Official guide, followed exactly: Argo Workflows Quick Start

We follow [Argo Workflows' Quick Start](https://argo-workflows.readthedocs.io/en/latest/quick-start/) word for word, in order,
on a throwaway kind cluster on a free GitHub runner, twice, and record whether each step does what the page says.

- Page read 31 Dec 2026; source `docs/quick-start.md` (blob 62f4b79) and `docs/walk-through/argo-cli.md` (blob 55eb3a4)
  on argoproj/argo-workflows main. Copies in `guide-as-read/`.
- The page says to put your version in `ARGO_WORKFLOWS_VERSION`; we put in the release GitHub marks Latest when the run starts.
- The page sends you to the GitHub Releases page for the CLI; we run that release's own Linux block as written.
- `check.sh` marks everything that isn't from the guide as `[ours]`. No cloud account, no secrets, $0.

Run: `OUT=evidence/local bash check.sh` (needs docker, kind, kubectl, curl, python3), or the `lab-kind` workflow.

## Result

Filled in after both attempts.
