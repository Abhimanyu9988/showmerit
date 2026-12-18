# Does a graceful stop during an outage delete the OpenTelemetry Collector's queue on disk when that queue is full?

[opentelemetry-collector #16705](https://github.com/open-telemetry/opentelemetry-collector/issues/16705) reports that it does, with `file_storage` and `sending_queue.batch` together.
Our article [OpenTelemetry Collector Restarts Mid-Outage](https://showmerit.com/abhimanyu/articles/opentelemetry-collector-restarts-mid-outage-file-storage/) recommends that pair, and our tests so far
never had a full queue. This lab fills it first.

`bash check.sh` downloads the official Collector contrib 0.165.0 and the newest release. Needs Linux x86-64, python3, curl and `gh`. No cloud, $0.
