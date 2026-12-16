# Reply check: a Flink job that keeps failing, counted two ways

For https://github.com/IndustryFusion/DigitalTwin/issues/1405. Same Flink version and restart settings as that project
(`flink:1.20.4`, `exponential-delay`, max backoff 2 min, checkpointing off) in Docker, with a SQL job whose query throws
on every row. Every 5 s for 20 minutes it reads Flink's REST API: job state, the `numRestarts` metric, and how many
entries `/jobs/<id>/exceptions?maxExceptions=1000` returns.

Question: does the exception history keep up with `numRestarts` once the job has failed more than 16 times (the default
`web.exception-history-size`)? Run: `bash check.sh`. Output: `evidence/`.
