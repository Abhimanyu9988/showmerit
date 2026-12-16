# What happens when you run kubectl apply: one part of Kubernetes switched off at a time

A no-cloud lab on a throwaway [kind](https://kind.sigs.k8s.io/) cluster (Kubernetes 1.34.0, kubectl 1.34.1). It applies a small
Deployment (3 nginx pods), records what kubectl asks the API server, what is stored, and what each part of Kubernetes does next.
Then it switches off one part at a time, applies again, waits 20 seconds, and counts what exists.

```bash
bash check.sh    # needs Docker, kind, kubectl, jq, python3; makes the cluster, runs every step, deletes the cluster
```

Results are in `evidence/run1` and `evidence/run2` (two separate GitHub-hosted runners). `results.tsv` holds the counts that must
match, `run.log` everything that was printed, and `timeline-*.txt` each change with milliseconds. Times differ between runs; counts
must not. Single-node cluster, default settings, client-side apply.
