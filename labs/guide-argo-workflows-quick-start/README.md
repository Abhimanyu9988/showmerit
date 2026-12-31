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

**Works: every step, 2 of 2** ([run 52912377139](https://github.com/Abhimanyu9988/showmerit/actions/runs/52912377139), both attempts, 31 Dec 2026).

Versions: Argo Workflows v4.1.8 (GitHub's Latest, 18 Dec 2026; controller, server and CLI), kind 0.30.0, Kubernetes 1.34.0, Ubuntu runner, 4 CPUs.

| Step | The page says | What happened (both attempts) |
|---|---|---|
| Version, namespace, `kubectl apply --server-side` | quick-start manifest applied | exit 0; namespace, 8 CRDs, controller, server, MinIO, httpbin. Two `Warning: unrecognized format "int32"/"int64"` lines from kubectl, harmless |
| CLI, the v4.1.8 release's "Mac / Linux" block | CLI installed, version printed | checksum OK, `argo: v4.1.8`, linux/amd64 (the block uses `sudo install`) |
| `argo submit -n argo --watch` hello-world | watches, reports success, stops | Succeeded; the watch stopped by itself after 26 s and 14 s |
| `argo list -n argo` | `hello-world-` plus random characters | one row, `hello-world-2tv9n` / `hello-world-vlr97`, Succeeded |
| `argo get -n argo @latest` | same information as at submit | Name, Namespace, Status and Duration the same as the watch's last screen |
| `argo logs -n argo @latest` | the run's logs | `hello world`, between the executor's own log lines |
| port-forward, https://localhost:2746 | the UI, after a TLS warning | 200, `<title>Argo`; without `-k` curl stops at the self-signed certificate (exit 60) |
| http instead of https | "a server-side error" | 400 "Client sent an HTTP request to an HTTPS server." |

Not checked as meant: the three clicks to submit from the UI (browser only). We checked that the UI's API lists the workflow
with no login (the quick-start server runs with `--auth-mode server` and `client`).
