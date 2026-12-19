# Does `max_size` keep every span with the default in-memory queue?

Our article [OpenTelemetry Collector Restarts Mid-Outage](https://showmerit.com/abhimanyu/articles/opentelemetry-collector-restarts-mid-outage-file-storage/) tells readers who export
over gRPC to set `sending_queue.batch.max_size`. [Collector issue 16692](https://github.com/open-telemetry/opentelemetry-collector/issues/16692) (15 Dec 2026) says that spans get lost when a
batch overflows `max_size`, if the alpha feature gate `pdata.useProtoPooling` is on and the queue is in memory. This lab checks our advice with the gate off (the default) and on.

`bash check.sh` downloads the official Collector contrib 0.165.0 and the newest release (0.167.0 on 17 Dec 2026). One gateway Collector takes spans over HTTP and exports them over gRPC to
a second Collector. Requests alternate between small and big, so batches overflow `max_size` again and again. The lab compares the span IDs the gateway answered 200 to with the span IDs that arrived.

Needs Linux x86-64, python3, curl and `gh` (only to look up the newest release; set `VERSIONS="0.165.0 0.167.0"` to do without). No cloud, $0.

## Result, 17 Dec 2026

Two separate GitHub runners, 2 versions, 2 repeats: 8 tries per row and gate setting ([run](https://github.com/Abhimanyu9988/showmerit/actions/runs/50132164062), `evidence/run1` and `evidence/run2`).

| Batch settings | Queue | Load | Lost, gate off (default) | Lost, gate on |
| --- | --- | --- | --- | --- |
| `min_size: 1000`, `max_size: 2000` (spans) | memory | 500 and 1,800 spans a request | 0 of 69,000 in 8 of 8 | 3,600 to 6,500 of 69,000, in 8 of 8 |
| `sizer: bytes`, `min_size: 1000000`, `max_size: 3000000` | memory | 300 and 2,800 spans of about 1 KB | 0 of 37,200 in 8 of 8 | 885 to 1,362 of 37,200, in 8 of 8 |
| `min_size: 1000`, `max_size: 2000` (spans) | disk | 500 and 1,800 spans a request | 0 of 69,000 in 8 of 8 | 0 of 69,000 in 8 of 8 |
| `enabled: true`, no `max_size` | memory | 500 and 1,800 spans a request | 0 of 69,000 in 8 of 8 | 0 of 69,000 in 8 of 8 |
| `sizer: bytes`, `min_size: 1000000`, `max_size: 3000000` | memory | 100 spans a request, backend down for the first 22 seconds | 0 of 12,000 in 8 of 8 | 0 of 12,000 in 8 of 8 |

- The loss is silent: no error line and no `Dropping data` in any gateway log (all 40 per machine came out empty after filtering for errors), and no `otelcol_exporter_send_failed_spans` metric.
- With the gate on, some spans also arrived twice, in 10 of the 16 tries that lost spans (`arrived_twice`).
- In the last row the requests are too small to overflow `max_size`, so the bug has nothing to bite on.
- How much is lost with the gate on differs from try to try. That something is lost doesn't.

Not tested: several tenants on one gateway, which the issue also describes, metrics or logs, and the byte-sized batch with the queue on disk.
The evidence files are copied from the job log.
