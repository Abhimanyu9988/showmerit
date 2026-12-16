# OpenTelemetry "Getting Started" for Kubernetes, followed exactly

Guide: https://opentelemetry.io/docs/platforms/kubernetes/getting-started/ (read 16 Dec 2026; the copy we followed is `guide-as-read.md`).

`bash check.sh` makes a kind cluster, runs the guide's commands in order, compares what the guide says with what happened, then deletes the cluster. Steps marked `[ours]` are not in the guide: waits, a test pod, counters.
