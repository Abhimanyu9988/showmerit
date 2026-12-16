# OpenTelemetry "Getting Started" for Kubernetes, followed exactly

Guide: https://opentelemetry.io/docs/platforms/kubernetes/getting-started/ (read 16 Dec 2026; the copy we followed is `guide-as-read.md`).

`bash check.sh` makes a kind cluster, runs the guide's commands in order, compares what the guide says with what happened, then deletes the cluster. Steps marked `[ours]` are not in the guide: waits, a test pod, counters.

## Result (16 Dec 2026)

Every command succeeds and both Collectors run. Pod logs, OTLP traces over gRPC, cluster metrics and events arrive. The kubelet metrics the guide describes don't: on default kind, `kubelet_stats` accepted 0 points in our 2 to 3 minute windows and every scrape failed, in all 4 attempts.

Cause: the chart (0.185.0) connects to the kubelet by node IP, and kind's default kubelet certificate has no IP in it (`x509: cannot validate certificate for 172.18.0.2 because it doesn't contain any IP SANs`).

Two ways past it, both measured over 75 seconds:

- Add `config.receivers.kubeletstats.insecure_skip_verify: true`: 1,204 to 1,209 points (4 of 4 attempts). The Collector then no longer checks the kubelet's identity, so this suits a test cluster.
- Recreate the cluster with `kind-signed-kubelet-cert.yaml` and approve the kubelet-serving certificate requests, guide values unchanged: 1,016 points (2 of 2 attempts, one-node cluster).

Runs: [first, kind 0.30.0](https://github.com/Abhimanyu9988/showmerit/actions/runs/49730612331), [second, kind 0.33.0](https://github.com/Abhimanyu9988/showmerit/actions/runs/49731754865). Console output of all 4 attempts is in `evidence/`. The first run's summary lines show 0 for the workaround because the lab looked up the receiver's old name; its raw counters show 1,209.
