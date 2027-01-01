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

## Result (1 Jan 2027, run 53099183824, 2 of 2 attempts; the same steps in runs 53097586996 and 53097976260)

Versions: Tekton Pipelines v1.6.0 (`latest/release.yaml`), tkn 0.47.1 (Latest, 4 Dec 2026), minikube v1.39.0 with Kubernetes v1.33.1 on the Docker driver, kubectl 1.34.1, Ubuntu 26.04.1 runner, 4 CPUs.

**The main route works, every step, in both attempts.**
- Tasks page: minikube start, cluster-info, the install, both pods 1/1 (32 s and 38 s), `task.tekton.dev/hello created`, the TaskRun, `hello-task-run True Succeeded`, and the log `Hello World`.
- Pipelines page: the goodbye Task, the Pipeline, `pipelinerun.tekton.dev/hello-goodbye-run created`, `tkn pipelinerun logs -f` shows both Tasks (11 to 12 s), and `minikube delete`.
- Two things to know. First, the page's sample output says `[hello : echo] Hello World!`, but the Task from the Tasks page echoes `Hello World`, so that is what you see (`evidence/run*/p7.txt`). Second, `kubectl get taskrun` typed the moment after the apply shows `Unknown Pending`; it says `True Succeeded` about 8 to 10 s later (`t9.txt`, `t9again.txt`).

**The CLI page's PPA block doesn't give you a current tkn** (Linux tab, "If you are using the latest releases of Ubuntu or Debian, you may use the TektonCD CLI PPA instead"; both attempts, `c2.txt`, `ppa-diagnosis.txt`, `ppa-check.txt`):
- On a fresh machine (the runner, clean `ubuntu:24.04` and `ubuntu:26.04`), root has no `~/.gnupg` and the `sudo gpg ... --recv-keys` line fails (`failed to create temporary file '/root/.gnupg/...'`, `No dirmngr`). apt then stops: `The repository '... eoan InRelease' is not signed`, exit 100.
- With `/root/.gnupg` made first: on Ubuntu 24.04 it installs `tektoncd-cli 0.8.0-2` (`Client version: 2020-04-01T10:57:38Z`), not 0.47.1; on 26.04 apt ignores the keyring (`unsupported filetype`: the block makes a gpg keybox file), exit 100.
- What worked: the `.deb` from the Releases page (the page's first Linux route) gives 0.47.1. On 24.04, a plain exported keyring and the `noble` series gives 0.37.0. The PPA serves no `resolute` (26.04) series.
- Already reported by someone else: [tektoncd/website#608](https://github.com/tektoncd/website/issues/608) (open since 31 May 2024: the same block installs a 2020 version).
- Not tried: a plain keyring on 26.04 with the `noble` or `eoan` series. A machine where root has used gpg before may already have `/root/.gnupg`.
