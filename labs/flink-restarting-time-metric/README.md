# The Flink receiver's restart time, next to Flink's own

Does `flink.job.restarting.time`, the metric added to the OpenTelemetry Flink receiver in December 2026, match Flink's `restartingTimeTotal`?
Part of [Count Flink Restarts in Splunk With OpenTelemetry](https://showmerit.com/abhimanyu/articles/count-flink-restarts-in-splunk-with-opentelemetry-3-pod/).

```bash
bash check.sh   # Docker, curl, jq and Python, about 13 minutes
```

Each test runs Flink's StateMachine example with fixed-delay restarts of 5 s. It loses its TaskManager three times with `docker stop` and once with a kill
and the network cut, and gets a new one each time. The Collector reads Flink every 10 s.

## Results, 18 December 2026

[Run 50198961873](https://github.com/Abhimanyu9988/showmerit/actions/runs/50198961873), two separate runners:

- Collector contrib 0.165.0 and 0.166.0 refuse the setting (`'metrics' has invalid keys: flink.job.restarting.time`), 0.167.0 accepts it.
- With Flink's `TOTAL_TIME` on, Flink 1.20.6 and 2.3.1: the metric grew by the same number of milliseconds as Flink's own total after each of the 16 losses,
  5,001 to 5,013 ms each time. It arrives as a monotonic, cumulative sum in ms.
- With Flink's default settings (1.20.6): `restartingTimeTotal` isn't in the REST API, and the receiver sent 0 points for the metric and 24 for the restart count.
- After a kill, Flink said RUNNING for another 12 to 16 s. That time isn't in the total, which grew by 5.0 s as after a normal stop.

`seconds REST state said RESTARTING` and `left RUNNING after` in the `result.txt` files are rough: Flink's REST answers can be about 3 s old, and in the first test of both
machines the script's clock put the second restart just before its own stop. The evidence files were copied from the job log. An earlier run,
[50196938480](https://github.com/Abhimanyu9988/showmerit/actions/runs/50196938480), gave the same totals, but its script cut the JobManager's lines too short to compare.

Not tested: sending the metric to Splunk, Kubernetes, and several jobs at once.
