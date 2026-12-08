---
title: 'AWS CLI v2 Rust Preview: aws s3 cp and sync, Native vs Python Path'
description: The AWS CLI v2 developer-preview build (2.40.0-preview1) runs aws s3 on new Rust code or the existing
  Python code, picked by AWS_CLI_NATIVE_ROUTER. Within each run, one binary, one AWS Emulator bucket and one set of
  files for both paths; two runners. 2,000
  small files went up in 0.80 and 0.79 s on the Rust path against 3.75 and 3.96 s on Python; sync down took 1.01 and
  1.18 s against 4.42 and 4.71 s. 9 of 12 parity commands matched byte for byte and a 10th apart from its
  transfer-rate figure; streaming to stdout and S3-to-S3 copy aren't on the Rust path yet and fell back to Python by
  default.
date: '2026-12-09'
linkedin_date: '2026-12-09'
author: Abhimanyu Bajaj
tags:
- aws-cli
- aws
- s3
- rust
lab_url: https://github.com/Abhimanyu9988/showmerit/tree/main/labs/aws-cli-v2-rust-preview-s3-cp-sync-native-vs-python
evidence_url: https://github.com/Abhimanyu9988/showmerit/tree/main/labs/aws-cli-v2-rust-preview-s3-cp-sync-native-vs-python/evidence
keep_share_image: true
laptop_text: Starts a throwaway Amazon Linux 2023 container, installs AWS Emulator and the AWS CLI v2 Rust preview build,
  runs 12 parity commands and 3 timed rounds of aws s3 cp, ls, sync and rm on the Rust and Python paths, and deletes
  the container. Free, no AWS account. Needs Docker plus a GitHub token in GH_TOKEN (or the preview zip in PREVIEW_ZIP,
  see the README); the lab part took under 2 minutes on a GitHub runner.
linkedin: |-
  AWS CLI v2 in Rust: 2,000-file upload, 3.75 s → 0.80 s.
  Same binary, same files. One env var changed.

  AWS is rewriting aws s3 in Rust inside AWS CLI v2; installers start shipping it in late December. The preview holds both paths, and AWS_CLI_NATIVE_ROUTER picks one. Same commands on both, AWS Emulator on localhost, 3 rounds on 2 GitHub runners (medians, run 1 / run 2):

  → cp up, 2,000 × 1 KiB: 3.75 / 3.96 s Python, 0.80 / 0.79 s Rust
  → sync down, 2,000 files: 4.42 / 4.71 s vs 1.01 / 1.18 s
  → rm, 2,003 objects: 3.18 / 3.26 s vs 0.54 / 0.66 s
  → 3 × 50 MiB up: 0.86 / 0.97 s vs 0.51 / 0.52 s

  Every download matched by sha256. Many small files gained most (4-6x vs about 2x for big files). Start-up also fell: a 3-entry ls took about 0.33 s on Python, 0.01 s on Rust.

  Output: 9 of 12 parity commands matched byte for byte, errors included; a 10th apart from its rate figure. cp to stdout and S3-to-S3 copy aren't on Rust yet: forced native, exit 255; by default they fell back to Python and worked.

  Try it first:
  1. Run your aws s3 steps with AWS_CLI_NATIVE_ROUTER=native in a test job; look for exit 255.
  2. Compare output, not just exit codes.
  3. Keep the preview out of production.

  https://showmerit.com/abhimanyu/articles/aws-cli-v2-rust-preview-s3-cp-sync-native-vs-python/

  Which aws s3 step is slowest in your pipelines?

  #AWS #AWSCLI #Rust #DevOps #showmerit
---

Many CI jobs that push build output to S3, or pull a folder of test data back, use `aws s3 cp` and `aws s3 sync`.
AWS announced on 17 Nov 2026 that those commands are being rewritten in Rust inside AWS CLI v2, and that the official
installers start shipping the change in late December. The developer preview has both code paths in one binary, so I
ran the same commands through each and timed them.

**With 2,000 small files, the Rust path was about 4 to 6 times faster in every command that moved or deleted them.**
Nine of twelve output checks matched byte for byte, and a tenth differed only in the transfer-rate figure of its
progress line. The other two are commands that aren't on the Rust path yet, and by default they fell back to Python and
worked.

**TL;DR**
- Tested: AWS CLI **2.40.0-preview1** (the Linux x86-64 preview build linked from
  [aws/aws-cli issue 10912](https://github.com/aws/aws-cli/issues/10912)), against **AWS Emulator 1.0.1111** on localhost
  in an Amazon Linux 2023 container. Within each run, one binary, one bucket and one generated data set for both paths
  (each runner made its own); only `AWS_CLI_NATIVE_ROUTER` changed. Default config. Two GitHub runners, 3 rounds each, every download checked against the source by sha256.
- **2,000 × 1 KiB, `cp --recursive` up:** 3.75 and 3.96 s on Python, **0.80 and 0.79 s** on Rust (medians, run 1 and
  run 2). Down: 4.56 and 4.63 s against 1.12 and 0.80 s. `sync` down: 4.42 and 4.71 s against 1.01 and 1.18 s.
  `rm --recursive` of 2,003 objects: 3.18 and 3.26 s against 0.54 and 0.66 s.
- **3 × 50 MiB:** up 0.86 and 0.97 s against 0.51 and 0.52 s; down 0.66 and 0.71 s against 0.30 and 0.38 s.
- **Start-up:** an `aws s3 ls` of 3 entries took 0.34 and 0.33 s on Python, 0.01 s on Rust.
- **Output:** 9 of 12 parity commands had the same exit code, stdout and stderr on both paths, byte for byte, including
  three error cases. A 10th, a single-file download, matched apart from the transfer-rate figure in its progress line. `aws s3 cp ... -` (to stdout) and an
  S3-to-S3 `cp` exited **255** when forced onto Rust; with the variable unset, the default, both exited 0 and printed
  the same output as Python (the S3-to-S3 copy apart from the transfer-rate figure in its progress line).
- Not tested: Amazon S3 itself, the CRT transfer client, the macOS, Windows and ARM64 builds, and `mv`.

## Why it matters

[Issue 10912](https://github.com/aws/aws-cli/issues/10912), "Announcing performance improvements to the AWS CLI", is the
primary source: high-level S3 commands (`ls`, `cp`, `mv`, `rm`, `sync`) are being "incrementally rewritten in Rust",
it's "still AWS CLI v2" with no change to commands, scripts or configuration, and "Official installers, install scripts,
and the `aws update` command will begin distributing the incremental performance improvements in late December". The
`awscli-2` RPM in Amazon Linux follows in early 2027. On 8 Dec 2026 the issue had 38 reactions (31 rocket, 7 +1) and the
[aws/aws-cli](https://github.com/aws/aws-cli) repository 17,406 stars.

The announcement also promises the same "commands, options and output formats" and the same "error messages and exit
codes". That is the second thing this lab checks: a faster `aws s3` only helps a pipeline if its scripts keep working.

## A few words first

- **AWS CLI v2** is the `aws` command. The `aws s3` commands are its high-level file commands, on top of the raw S3 API.
- **The Rust path and the Python path.** The preview binary contains the new Rust code and the existing Python code
  (`aws --version` on the Python path prints `aws-cli/2.40.0-preview1 Python/3.14.8`).
  `AWS_CLI_NATIVE_ROUTER=python` always uses Python. `=native` forces Rust and, per the issue, "will exit with status
  code 255 if a command isn't fully supported yet". Unset, it's `auto`: Rust when available, otherwise Python.
- **AWS Emulator** runs AWS services such as S3 on your own machine at `https://127.0.0.1:9297`, with no account and no
  bill. Using it on localhost removes internet distance, S3 latency and throttling from the test; the timings still
  include the emulator's own work on loopback, the same for both paths.

## How the lab works

[`check.sh`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/aws-cli-v2-rust-preview-s3-cp-sync-native-vs-python/check.sh)
starts an Amazon Linux 2023 container, installs AWS Emulator from its RPM, and downloads the preview build: artifact
14364507362 ("aws-linux-x86_64", from aws/aws-cli run 44151768125 on the `native` branch). GitHub only serves Actions
artifacts to a signed-in user, so the lab uses a GitHub token for that one download and unsets it before the binary
runs. The zip held an `aws` executable and a `commit` file; the zip's sha256 is in each run log. It then starts the emulator and exports
its client settings (`AWS_ENDPOINT_URL`, `AWS_CA_BUNDLE`, the emulator's config and credentials files, `AWS_REGION`).

[`run.sh`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/aws-cli-v2-rust-preview-s3-cp-sync-native-vs-python/run.sh)
makes 2,000 files of 1 KiB and 3 files of 50 MiB from random bytes, creates one bucket, and then:

1. **Parity.** Runs 12 `aws s3` commands once with `AWS_CLI_NATIVE_ROUTER=python` and once with `=native`, and saves
   exit code, stdout and stderr of each under
   [`evidence/run1/parity/`](https://github.com/Abhimanyu9988/showmerit/tree/main/labs/aws-cli-v2-rust-preview-s3-cp-sync-native-vs-python/evidence/run1/parity).
   The commands that the Rust path refused are run again with the variable unset.
2. **Timing.** Each round, on each path, times one command at a time:

```bash
aws s3 ls s3://$B/parity/                                   # 3 entries: mostly start-up
aws s3 cp /tmp/data/small s3://$B/$P/small/ --recursive --only-show-errors
aws s3 ls s3://$B/$P/small/ --recursive                     # expects 2,000 lines
aws s3 cp s3://$B/$P/small/ /tmp/out/small --recursive --only-show-errors   # sha256 of the tree must match
aws s3 sync s3://$B/$P/small/ /tmp/out/sync                 # sha256 must match
aws s3 sync s3://$B/$P/small/ /tmp/out/sync                 # again: must copy 0 files
aws s3 cp /tmp/data/large s3://$B/$P/large/ --recursive --only-show-errors
aws s3 cp s3://$B/$P/large/ /tmp/out/large --recursive --only-show-errors   # sha256 must match
aws s3 rm s3://$B/$P/ --recursive --only-show-errors        # then 0 objects must be left
```

Three rounds, and the order of the paths changes each round (Python first, then Rust first, then the default first), so
neither path always runs on a warmer cache. A command only counts if it exits 0 and its check passes; all 81 timed commands
in each run did. GitHub Actions ran it twice, on two separate 4-CPU runners
([run 48063090442](https://github.com/Abhimanyu9988/showmerit/actions/runs/48063090442); runners 1000009549 and 1000009550).

## What the runs showed

![Median seconds of 3 rounds in run 1 and run 2, Python path vs Rust (native) path, for nine aws s3 commands, from evidence/run1 and run2 timing.tsv](/abhimanyu/articles/aws-cli-v2-rust-preview-s3-cp-sync-native-vs-python/summary.png)

| Command | Python, run 1 / run 2 | Rust, run 1 / run 2 | Python ÷ Rust |
| --- | --- | --- | --- |
| `ls`, 3 entries | 0.34 / 0.33 s | 0.01 / 0.01 s | Rust under 0.1 s |
| `cp --recursive` up, 2,000 × 1 KiB | 3.75 / 3.96 s | 0.80 / 0.79 s | 4.7–5.0× |
| `ls --recursive`, 2,000 keys | 0.62 / 0.65 s | 0.04 / 0.04 s | Rust under 0.1 s |
| `cp --recursive` down, 2,000 files | 4.56 / 4.63 s | 1.12 / 0.80 s | 4.1–5.8× |
| `sync` down, 2,000 files | 4.42 / 4.71 s | 1.01 / 1.18 s | 4.0–4.4× |
| `sync` again, nothing to copy | 0.72 / 0.80 s | 0.06 / 0.07 s | Rust under 0.1 s |
| `cp --recursive` up, 3 × 50 MiB | 0.86 / 0.97 s | 0.51 / 0.52 s | 1.7–1.9× |
| `cp --recursive` down, 3 × 50 MiB | 0.66 / 0.71 s | 0.30 / 0.38 s | 1.9–2.2× |
| `rm --recursive`, 2,003 objects | 3.18 / 3.26 s | 0.54 / 0.66 s | 4.9–5.9× |

Times are rounded to 0.01 s, so there's no ratio where Rust took under 0.1 s. Every round's value is in
[`run1/summary.txt`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/aws-cli-v2-rust-preview-s3-cp-sync-native-vs-python/evidence/run1/summary.txt)
and [`run2/summary.txt`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/aws-cli-v2-rust-preview-s3-cp-sync-native-vs-python/evidence/run2/summary.txt).

Two patterns stand out. **Many small files gain the most:** the 2,000-file commands were 4 to 6 times faster, while the
three 50 MiB files were about 2 times faster. And **start-up is part of it:** listing 3 entries cost about a third of a
second on Python and a hundredth on Rust. A pipeline that calls `aws s3` dozens of times pays that start-up every time.

With the variable unset, the default, every timed command's median came within 0.25 s of the Rust column in both runs
and was faster than the Python median (the `auto` values are in the same summaries). So in this preview build the default already
picks Rust for these commands.

## Did the output stay the same?

![Exit codes and output comparison for 12 aws s3 commands on the Python and Rust paths, from evidence/run1/parity.tsv](/abhimanyu/articles/aws-cli-v2-rust-preview-s3-cp-sync-native-vs-python/parity.png)

For 9 of the 12 commands, the exit code, stdout and stderr were byte for byte the same on both paths in both runs.
That includes the three error cases, word for word:

- a missing key: exit 1, `fatal error: An error occurred (404) when calling the HeadObject operation: Key "parity/missing.txt" does not exist`
- a missing bucket: exit 254, `aws: [ERROR]: An error occurred (NoSuchBucket) when calling the ListObjectsV2 operation: The specified bucket does not exist`
- a missing local file: exit 255, `aws: [ERROR]: The user-provided path /tmp/data/parity/nothing-here.txt does not exist.`

The 10th, a single-file download (`aws s3 cp s3://BUCKET/parity/a.txt got`), prints a progress line with the measured
transfer rate: `(1.3 KiB/s)` on Python in both runs, `(4.7 KiB/s)` and `(5.7 KiB/s)` on Rust. Masking only that figure,
its stdout was the same, and the downloaded file had the same sha256. The raw output of every command is saved, so you
can diff it yourself.

The two commands that differed aren't on the Rust path yet:

- `aws s3 cp s3://BUCKET/parity/a.txt -` (stream an object to stdout)
- `aws s3 cp s3://BUCKET/parity/a.txt s3://BUCKET/parity-copy/a.txt` (S3-to-S3 copy)

Forced onto Rust, both exited 255 with
`aws: AWS_CLI_NATIVE_ROUTER=native: native implementation unavailable (unsupported_operand); Python fallback disabled`.
That is the behaviour the issue describes. With the variable unset, both exited 0 and printed the same output as the
Python path (apart from the rate figure). So scripts that use them keep working; they just don't get faster yet.

## What you can do now

- **Find your commands that aren't on Rust yet before the installers ship it.** Run your `aws s3` steps in a test job
  with the preview and `AWS_CLI_NATIVE_ROUTER=native`; an exit 255 with `native implementation unavailable` names a
  command that will stay on Python. With the default (`auto`) it still runs.
- **Compare output as well as exit codes**, if a script parses `aws s3 ls` or `sync --dryrun`. In this lab those
  matched, including the `--human-readable --summarize` totals.
- **Expect the biggest change where there are many small objects:** artifact folders, test fixtures, static sites.
  Here a few large files were about 2 times faster, the 2,000-file runs 4 to 6 times.
- **Keep the preview out of production.** AWS says not to use these builds in production, and they are unsigned. The
  same goes for `AWS_CLI_NATIVE_ROUTER`, which the issue says "will not be indefinitely supported".

## Try it yourself

```bash
git clone https://github.com/Abhimanyu9988/showmerit
cd showmerit/labs/aws-cli-v2-rust-preview-s3-cp-sync-native-vs-python
GH_TOKEN=<any GitHub token> bash check.sh
```

Needs Docker. If you'd rather not use a token, download the "Linux x86-64" build from the link in
[issue 10912](https://github.com/aws/aws-cli/issues/10912) while signed in to GitHub and run
`PREVIEW_ZIP=/path/to/aws-linux-x86_64.zip bash check.sh`. Results land in `evidence/local/`: `run.log`,
`timing.tsv`, `summary.txt`, `parity.tsv` and the raw output of every parity command. `SMALL_N`, `LARGE_N` and `REPS`
change the number of files and rounds.

## What this lab didn't test

- **Amazon S3 itself.** Every call went to AWS Emulator on localhost, so network distance, S3 request latency and
  throttling are not in these numbers. Against S3 the gap may be larger or smaller.
- **The CRT transfer client** (`aws configure set s3.preferred_transfer_client crt`), which the issue recommends "to
  maximize performance improvements". Both paths ran with the default config.
- **`aws s3 mv`**, uploads from stdin, and options beyond the ones shown.
- The macOS, Windows and Linux ARM64 builds, and builds newer than this preview.
- The released AWS CLI v2 from AWS's installers. Both paths here are inside the same preview binary.

## Every file in this lab

- [`README.md`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/aws-cli-v2-rust-preview-s3-cp-sync-native-vs-python/README.md)
- [`check.sh`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/aws-cli-v2-rust-preview-s3-cp-sync-native-vs-python/check.sh)
- [`run.sh`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/aws-cli-v2-rust-preview-s3-cp-sync-native-vs-python/run.sh)
- [`evidence/`](https://github.com/Abhimanyu9988/showmerit/tree/main/labs/aws-cli-v2-rust-preview-s3-cp-sync-native-vs-python/evidence): both runs' logs, timing and parity tables, and the raw output of every parity command

## Sources

- [aws/aws-cli issue 10912: Announcing performance improvements to the AWS CLI](https://github.com/aws/aws-cli/issues/10912)
- [The `native` branch of aws/aws-cli](https://github.com/aws/aws-cli/tree/native)
- [AWS CLI install guide](https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html)
- [aws/aws-emulator on GitHub](https://github.com/aws/aws-emulator)
