# AWS CLI v2 Rust preview: `aws s3` on the native and Python paths

Read the write-up: [AWS CLI v2 Rust Preview: aws s3 cp and sync, Native vs Python Path](https://showmerit.com/abhimanyu/articles/aws-cli-v2-rust-preview-s3-cp-sync-native-vs-python/)

AWS is rewriting the high-level `aws s3` commands of AWS CLI v2 in Rust ([aws/aws-cli#10912](https://github.com/aws/aws-cli/issues/10912)).
The developer-preview build carries both code paths, and `AWS_CLI_NATIVE_ROUTER=python|native` picks one.
This lab runs the same commands on both paths against AWS Emulator inside a throwaway Amazon Linux 2023 container: within
each run, one binary, one bucket and one generated data set for both paths. No AWS account, no cloud cost.

What it measures:

1. Parity: 12 small `aws s3` commands (listings, a download, stdout streaming, three error cases, a dry-run sync,
   a copy, a delete). Exit code, stdout and stderr from each path are saved under `evidence/run*/parity/` and compared.
2. Timing: an `ls` of 3 entries (mostly start-up), then 2,000 files of 1 KiB and 3 files of 50 MiB through `cp` up,
   `ls`, `cp` down, `sync` down, `sync` again (nothing to copy), `cp` up and down of the large files, and `rm`. Three
   rounds on the python, native and default (variable unset) paths, the order rotating each round, and every download
   checked against the source by sha256.

Run it: `GH_TOKEN=<any GitHub token> bash check.sh`, or download the "Linux x86-64" preview build from the issue in
your browser and run `PREVIEW_ZIP=/path/to/the.zip bash check.sh`. Needs Docker.

Limits: a localhost emulator, not Amazon S3, so network distance and S3 throttling are not in these numbers; default
config on both paths (no CRT transfer client); a developer-preview build that AWS says not to
use in production. The preview binaries are unsigned; the lab only runs them inside the container.
