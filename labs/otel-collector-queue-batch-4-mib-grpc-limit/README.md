# The Collector kept its queue through the outage. Does the batch fit through gRPC afterwards?

Our article [OpenTelemetry Collector Restarts Mid-Outage](https://showmerit.com/abhimanyu/articles/opentelemetry-collector-restarts-mid-outage-file-storage/) turns on
batching in the exporter and sends over HTTP. This lab takes the same queue settings and sends over gRPC, where an OpenTelemetry Collector accepts messages up to 4 MiB by default.

`bash check.sh` downloads the official Collector contrib 0.165.0 (the article's version) and the newest release (0.167.0 on 17 Dec 2026). Each case runs twice per version:

1. Start a gateway Collector while its backend is down. Send 12,000 spans in 12 seconds, 100 per request, about 1 KB each (1,022 bytes in protobuf, most of it the SQL text).
2. Wait 10 seconds. Then restart the gateway (SIGTERM), or leave it running.
3. Start the backend, another Collector. Compare the span IDs the gateway answered 200 to with the span IDs that reached the backend.

Needs Linux x86-64, python3, curl and `gh` (only to look up the newest release; set `VERSIONS="0.165.0 0.167.0"` to do without). No cloud, $0.

## Result, 17 Dec 2026

Two separate GitHub runners, 2 versions, 2 repeats: 8 tries per case, and every try of a case gave the same count
([run](https://github.com/Abhimanyu9988/showmerit/actions/runs/50094687980), `evidence/run1` and `evidence/run2`).

| Exporter and batch settings | Queue | Gateway restarted | Lost, of 12,000 accepted |
| --- | --- | --- | --- |
| gRPC, `batch: enabled: true` | disk | yes | 8,200 |
| gRPC, `batch: enabled: true` | disk | no | 8,200 |
| gRPC, `batch: enabled: true` | memory | no | 8,200 |
| gRPC, `min_size: 1000`, `max_size: 2000` (spans) | disk | yes, and no | 0 |
| gRPC, `sizer: bytes`, `min_size: 1000000`, `max_size: 3000000` | disk | yes, and no | 0 |
| gRPC, `batch: enabled: true`, backend with `max_recv_msg_size_mib: 64` | disk | yes | 0 |
| gRPC, no batch | disk | yes | 0 |
| HTTP, `batch: enabled: true` (the article's settings) | disk | yes | 0 |

- The loss is one batch of 8,200 spans, about 8 MiB: the default `min_size` of 8,192, plus the rest of the request that crossed it. The backend refused it with
  `ResourceExhausted ... larger than max 4194304`, and the gateway doesn't retry that: `Exporting failed. Dropping data.`
- `otelcol_exporter_send_failed_spans` showed 8,200 in those runs and the queue was back at 0.
- `max_size: 2000` on its own is refused at start: `max_size (2000) must be greater or equal to min_size (8192)` (`only-max-size.txt`).
- In the runs with a restart, the old gateway also logs `Dropping data` with `interrupted due to shutdown`. With the queue on disk those spans were not lost: they arrived after the restart
  in every case that lost nothing.

Not tested: other span sizes, metrics or logs, a backend that isn't a Collector, a queue bigger than 12,000 spans, a kill (SIGKILL).
The evidence files are copied from the job log; a long block that repeats on every log line (`resource`) is cut out.
