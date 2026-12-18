# VictoriaStack: from the batch processor to exporter batching

Question: https://github.com/VictoriaMetrics/VictoriaStack/issues/20 (Collector Contrib 0.167.0, VictoriaStack single-node, commit 7e42e81).

`bash check.sh` starts their own Docker Compose demo at that commit, without Grafana and the two alerting containers, and runs it with three Collector configs:

- `batch`: their config, unchanged.
- `moved`: `batch` processor removed, `sending_queue.batch.enabled: true` on the three exporters.
- `sized`: the same, plus `sizer: items` and `queue_size: 100000`.

For each: is the warning there, do metrics, logs and traces of their demo arrive, and what happens when the backend's entry point (`vmstack`) is off, first with their demo's own traffic (60 s), then with about 60 single-span requests a second (30 s of a 50 s run).

Needs Linux, Docker with Compose, git, python3. No cloud, $0.
