# AWS Emulator: what a restart keeps, and three ways to have the data again

AWS's user guide says the emulator keeps all resources in memory and deletes them when it stops. Issue
[#20](https://github.com/aws/aws-emulator/issues/20) asks for persistence. This lab measures what a test setup loses each
way the emulator can go down, what a client that was already running sees afterwards, and how long three ways back take.

The data: an S3 bucket (100 small objects and one of 10 MiB), an SQS queue (20 messages sent, 5 received and deleted) and
a DynamoDB table (50 items, one updated). `state.sh` reads it all back; complete data reads
`s3=101 big=ok sqs=15 ddb=50 o007=paid`.

| Case | What happens |
| --- | --- |
| stop, kill, restart | `docker stop`, `docker kill`, `docker restart`, with `~/.aws/emulator` on a named volume |
| idle | the emulator's own `--idle-timeout 20` |
| pause | `docker pause` for 60 seconds, then `docker unpause` |
| reseed | restart, then the same seed script again, timed |
| export | S3 and DynamoDB copied to files, restart, copied back, timed (queue messages are not exported) |
| emupersist | [emupersist](https://github.com/beansandroasters/emupersist), a third-party proxy built from a pinned commit, records the writes and replays them at the next start |

## Run it

```bash
git clone https://github.com/Abhimanyu9988/showmerit && cd showmerit/labs/aws-emulator-restart-persistence
bash check.sh      # needs Docker; results in evidence/local/
```

No AWS account and no cloud cost. `summary.tsv` has no timings, so two runs can be compared with `diff`.

## Limits

One emulator version per run, one container, x86-64, AWS CLI v2 only, three services, small data. emupersist is not an
AWS product. The emulator runs with telemetry off.

## Files

- `check.sh`: builds the image and runs every case. `Dockerfile`: the emulator, AWS CLI v2 and emupersist.
- `seed.sh`, `state.sh`: create the data, read it back. `export.sh`, `import.sh`: the file copy. `env.sh`: client settings.
- `evidence/`: both GitHub runs' results and logs.
