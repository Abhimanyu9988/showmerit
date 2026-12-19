# AWS Emulator S3 and SQS limits, retested

Four open reports say AWS Emulator refuses writes at a size or count that Amazon S3 and SQS accept. All four were filed
on 12 Nov 2026 against emulator 1.0.322. This lab runs each report's own sizes and commands on the emulator its latest-release RPM link installs (1.0.1172 on 10 Dec 2026), then
goes past them, with AWS CLI v2 at default settings, inside a throwaway Amazon Linux 2023 container.

| Case | Report | What runs |
| --- | --- | --- |
| 67 | [#67](https://github.com/aws/aws-emulator/issues/67) PutObject of 16 MiB or more refused with HTTP 413 | `s3api put-object` of 16,773,120 bytes and 16 MiB - 1 byte, then 16, 20, 64 and 100 MiB three times each; every stored object read back and compared by sha256; one refused 20 MiB call with `--debug`; the request headers and a binary search for the largest body stored, with the CLI's default checksum setting and with `AWS_REQUEST_CHECKSUM_CALCULATION=when_required`; then `s3 cp` of 64 MiB (multipart) as contrast |
| 73 | [#73](https://github.com/aws/aws-emulator/issues/73) PutObject refused past 64 MiB in a bucket or 128 MiB in total | the issue's script: five 15 MiB objects in one bucket, four in each of two more; then up to 60 more in a fourth bucket (900 MiB in it, 1,095 MiB in all), stopping at the first refusal |
| 30 | [#30](https://github.com/aws/aws-emulator/issues/30) 1,000 objects per bucket | 1,001 objects in one bucket, 9,000 and 15,000 in two more (25,001 in all); `list-objects-v2` page 1 and 2; one `delete-objects` request with 1,000 keys |
| 74 | [#74](https://github.com/aws/aws-emulator/issues/74) SQS OverLimit past 1,000 messages or 8 MiB in a queue | the issue's script: batches of 10 one-byte messages (300 one at a time, then to 1,001 batches, 8 at a time), then up to 40 messages of 256,001 bytes in each of five queues (up to about 49 MiB in all), moving to the next queue after a refusal |

Each row of `evidence/run*/results.tsv` is one call (or a named batch of calls) with its exit code and the first line
of its error, or what was read back. The run also saves `aws-emulator --help`, the emulator's memory use after each
case, and its log lines that name a limit.

## Run it

```bash
git clone https://github.com/Abhimanyu9988/showmerit && cd showmerit/labs/aws-emulator-s3-limits-retested
bash check.sh      # needs Docker; results in evidence/local/results.tsv and run.log
```

No AWS account and no cloud cost. A few minutes; it writes about 1 GiB of test files inside the container.

## Limits

A localhost emulator in one container on a GitHub runner, x86-64 only, one emulator version per run. AWS CLI v2 only.
It does not compare against Amazon S3 or SQS; the AWS side is what the AWS docs quoted in each issue say.

## Files

- `check.sh`: starts the container, installs AWS CLI v2 and the emulator RPM, starts the emulator, runs `run.sh`.
- `run.sh`: the cases above.
- `evidence/`: both GitHub runs' logs and results.
