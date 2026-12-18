# Does a graceful stop during an outage delete the OpenTelemetry Collector's queue on disk when that queue is full?

[opentelemetry-collector #16705](https://github.com/open-telemetry/opentelemetry-collector/issues/16705) reports that it does, with `file_storage` and `sending_queue.batch` together.
Our article [OpenTelemetry Collector Restarts Mid-Outage](https://showmerit.com/abhimanyu/articles/opentelemetry-collector-restarts-mid-outage-file-storage/) recommends that pair, and our tests so far
never had a full queue. This lab fills it first.

`bash check.sh` downloads the official Collector contrib 0.165.0 and the newest release. Needs Linux x86-64, python3, curl and `gh`. No cloud, $0.

## Result, 18 Dec 2026

Not here. Two separate GitHub runners, versions 0.165.0 and 0.167.0, 2 repeats: 8 tries per case, and both machines gave the same table
([run](https://github.com/Abhimanyu9988/showmerit/actions/runs/50368672015), `evidence/run1` and `evidence/run2`). In every try the queue was full when the gateway got SIGTERM.

| Exporter, queue and batch settings | In the queue | Still unread when it stopped | Lost |
| --- | --- | --- | --- |
| gRPC, 1,000 requests, `batch` with `flush_timeout: 200ms`, `min_size: 8192` | 8,000 small spans | 0 requests | 0 of 8,000 |
| The same without `batch` | 8,000 small spans | 990 | 0 of 8,000 |
| The same with `batch`, about 1 KB per span | 8,000 spans, about 8 MB | 0 | **8,000 of 8,000** |
| The same, backend with `max_recv_msg_size_mib: 64` | 8,000 spans, about 8 MB | 0 | 0 of 8,000 |
| HTTP, 100,000 spans, `batch: enabled: true` (the article's settings) | 100,000 spans | 98 | 0 of 100,000 |
| The same without `batch` | 100,000 spans | 990 | 0 of 100,000 |
| gRPC, 100,000 spans, `batch` with `max_size: 3000000` bytes (the article's gRPC settings) | 100,000 spans | 0 | 0 of 100,000 |

- The stop itself deleted nothing, also where the old gateway logged `Dropping data` with `interrupted due to shutdown`.
- The total loss came after the restart: everything went out as one batch, the backend refused it (`received message after decompression larger than max 4194304`), and the gateway doesn't retry that.
- The first run of this lab, [50365771096](https://github.com/Abhimanyu9988/showmerit/actions/runs/50365771096), kept 20 senders waiting on the full queue. That held the stop up for 30 seconds on 0.167.0 and for more than
  90 on 0.165.0, where the lab then killed it. It lost nothing either, but those 0.165.0 tries weren't a graceful stop, so they don't count here.

Not tested: logs from journald with a full queue, a batch setup with most requests still unread, sources that read again from a saved position. So this doesn't rule out the cause the issue describes.
