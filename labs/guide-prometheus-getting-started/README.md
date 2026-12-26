# Prometheus "Getting started", followed exactly

Guide: https://prometheus.io/docs/prometheus/latest/getting_started/ (source `docs/getting_started.md`, blob bbb42ab, the same on prometheus/prometheus main e358251 of 25 Dec 2026 and on `release-3.17`; read 26 Dec 2026; the live page said the same that day). Copy in `guide-as-read/`.

Runs on a standard GitHub runner (Ubuntu 26.04.1, x86_64, 4 CPUs), twice: `lab-docker.yml` with `lab=guide-prometheus-getting-started`. No Docker, cloud account, secret or sign-up needed. Every command and file comes out of the page's own code blocks (`blocks.py`); anything marked `[ours]` in `check.sh` is not in the guide.

## Result, 26 Dec 2026: works, all 13 steps, 2 of 2

Run: https://github.com/Abhimanyu9988/showmerit/actions/runs/51906558622 (evidence in `evidence/run1`, `evidence/run2`). First try, with waits that were too short: https://github.com/Abhimanyu9988/showmerit/actions/runs/51906251712 (`evidence/first-try-51906251712/`).
Prometheus 3.17.0 and Node Exporter 1.13.1, the first linux-amd64 links on https://prometheus.io/download/ that day (sha256 matched the page, 2 of 2).

| Step | Guide says | Both attempts |
|---|---|---|
| 1 download, `tar xvfz prometheus-*.tar.gz`, `cd prometheus-*/` | extract and change into it | yes, prometheus-3.17.0.linux-amd64 |
| 2 save `prometheus.yml` | a configuration that scrapes Prometheus itself | valid (`promtool check config`, ours) |
| 3 `./prometheus --config.file=prometheus.yml` | starts; status page on :9090; /metrics | ready in 1 s; :9090 goes to /query; /metrics answers |
| 4 `prometheus_target_interval_length_seconds` | several series, labels for percentiles and intervals | 5 series, labels `quantile` and `interval` |
| 5 `{quantile="0.99"}` | only the 99th percentile | 1 series, about 5.0 s |
| 6 `count(...)` | the number of series | 5 |
| 7 `rate(prometheus_tsdb_head_chunks_created_total[1m])` | a graph | a series with 17 and 23 points over 2 minutes |
| 8 three Node Exporters on 127.0.0.1:8080-8082 | targets listening on those ports | yes, `node_cpu_seconds_total` on each |
| 9 add job `node`, restart | 3 endpoints UP, 8080/8081 `group="production"`, 8082 `group="canary"`; one series per CPU and mode per instance | yes; 32 series per instance (4 CPUs, 8 modes); the page's example series is there |
| 10 `avg by (job, instance, mode) (rate(node_cpu_seconds_total[5m]))` | try graphing it | 16 series |
| 11 rules file + new `prometheus.yml`, restart | `job_instance_mode:node_cpu_seconds:avg_rate5m` is available | yes, after 7-8 s, rule health ok |
| 12 `kill -s SIGHUP <PID>` | reloads without a restart | still running, second "Completed loading" in the log, reload timestamp moved |
| 13 `kill -s SIGTERM <PID>`, then `SIGINT` | clean shutdown | exit 0 both, "See you next time!" |

Things to know:
1. "Give it a couple of seconds": asked 4 to 15 s after the start, steps 4 to 7 returned no data (first try, 2 of 2). In the second run the first answer to step 4's query came 13 s after the start (2 of 2). The metric records the gap between two scrapes, and the page's own config scrapes every 5 s, so it likely needs two or three scrapes first. A reader exploring the UI won't notice; a script that copies the page will.
2. On the live page, the example series under step 9 (`node_cpu_seconds_total{cpu="0",...}`) shows as an inline line with stray backticks, not a code block: in the source its fences start with a zero-width space (U+200B, lines 195 and 197 of blob bbb42ab). Display only.
3. The download page also lists 3.13.7 (second link); we took the first, 3.17.0.

Our miss: `check.sh`'s "first in /metrics after" number is wrong (65 s, then "more than 90 s"): `curl | grep -q` under `pipefail` counts a hit as a miss. `evidence/run*/metrics-interval.txt` shows the metric was there.

Not tested: the web UI's clicks themselves (we asked the HTTP API the UI uses: `/api/v1/query`, `/api/v1/targets`, `/api/v1/label/__name__/values` for Explore metrics), other platforms, Ctrl+C at a terminal.
