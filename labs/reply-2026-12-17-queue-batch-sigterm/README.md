# Does a graceful stop during an outage keep the Collector's queue on disk?

Checks our article [OpenTelemetry Collector Restarts Mid-Outage](https://showmerit.com/abhimanyu/articles/opentelemetry-collector-restarts-mid-outage-file-storage/) against
[opentelemetry-collector issue 16705](https://github.com/open-telemetry/opentelemetry-collector/issues/16705), which reports that stopping a Collector with SIGTERM
while its backend is down deletes the whole queue on disk when `sending_queue.batch` is on.

`bash check.sh` downloads the official Collector contrib 0.165.0 (the article's version) and 0.167.0 (the issue's version), then runs each case three times: backend
down, send data, stop the Collector, start the backend, start the Collector again on the same queue directory, and count what arrives.

- `ours-*`: the article's exporter settings with an OTLP receiver. The spans the Collector answered 200 to are compared, by span ID, with the ones that arrived.
  `ours-small-queue-*` uses the default queue size of 1,000 with `block_on_overflow`, so the queue is full.
- `journald-*`: the issue's own config and steps. The 8,000 journal entries are compared with the ones that arrived.

Needs Linux x86-64, python3, curl and, for the journald cases, a system journal your user can read. No cloud, $0.

## Result (17 Dec 2026, two runners, same result on 0.165.0 and 0.167.0)

- **The article's settings lost nothing:** 0 lost in 72 of 72 runs (6 cases, 3 repeats, 2 versions, 2 runners). Cases: 1,500 and 8,000 spans with batch on, 8,000 with batch off, and a full queue of 1,000 with batch on and off, all with SIGTERM; and 8,000 with batch on and SIGKILL. Batch off with SIGKILL wasn't tested ([run](https://github.com/Abhimanyu9988/showmerit/actions/runs/50081063482)).
- **The issue's settings lost all 8,000 journal entries, with SIGTERM and with SIGKILL,** and the log after the restart shows why here. The Collector sent the whole backlog as
  one batch of about 9.4 MB. The backend's gRPC limit is 4 MiB, so it answered `ResourceExhausted ... received message after decompression larger than max 4194304`, which isn't
  retried: `Exporting failed. Dropping data. dropped_items: 8000`.
- **With the backend's limit raised to 64 MiB, nothing was lost,** SIGTERM or SIGKILL, 2 of 2 each ([run](https://github.com/Abhimanyu9988/showmerit/actions/runs/50086237556)).
- Without `batch`, nothing was lost either (SIGTERM only).

Not the same as the issue in one way: our queue held about 84 requests (around 100 entries each), not 1,000, so it never filled up. A full queue may still lose data for the reason
the issue gives. Not tested here: limiting the batch on the sending side with `max_size`.
