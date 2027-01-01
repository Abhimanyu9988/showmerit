# Tekton "Getting started" (Tasks, then Pipelines), followed word for word

- Guides: [Getting started with Tasks](https://tekton.dev/docs/getting-started/tasks/) and [Getting Started with Pipelines](https://tekton.dev/docs/getting-started/pipelines/), read 1 Jan 2027 ("Last modified July 22, 2025", commit aa6e0f7). Source: tektoncd/website main, `content/en/docs/Getting-started/tasks.md` blob 5eb4657, `pipelines.md` blob c9d3925.
- Prerequisites the pages link to, run as written: minikube's Get Started page (Linux x86-64 stable binary) and the Tekton CLI page's Linux tab (tektoncd/cli `docs/README.md` blob 8071c72).
- Copies of all four pages as read are in `guide-as-read/`. `blocks.py` cuts the code blocks from them; `check.sh` runs them in order and marks everything it adds with `[ours]`.
- Runs on a free GitHub runner (`lab-kind.yml`, two attempts on separate runners). No cloud account, no sign-up, no secrets.

## Run it yourself

```bash
OUT=evidence/local bash labs/guide-tekton-getting-started/check.sh
```

Needs Docker, kubectl, curl, python3 and sudo. It makes a minikube cluster and deletes it at the end.

## Result

Filled in after both attempts have run.
