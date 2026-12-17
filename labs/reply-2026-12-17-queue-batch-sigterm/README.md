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
