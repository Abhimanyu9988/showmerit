# AWS CLI v2 from the official installer: is `aws s3` on Rust yet, and what changed?

AWS says its official installers start shipping the Rust `aws s3` commands in late December 2026
([aws/aws-cli#10912](https://github.com/aws/aws-cli/issues/10912)). Our first lab tested the developer preview:
[AWS CLI v2 Rust Preview: aws s3 cp and sync, Native vs Python Path](https://showmerit.com/abhimanyu/articles/aws-cli-v2-rust-preview-s3-cp-sync-native-vs-python/).
This one installs what a reader would install.

Three AWS CLIs side by side in one throwaway Amazon Linux 2023 container, all with default settings, against one
AWS Emulator on localhost:

| Name | What it is |
| --- | --- |
| `pinned` | official installer, version 2.39.7 (9 Nov 2026), from before the announcement; runs on Python |
| `latest` | official installer, whatever AWS serves at the time of the run |
| `preview` | the Rust developer preview from the issue (2.40.0-preview1), as a known Rust build |

1. Is Rust inside? `aws s3 cp s3://... -` with `AWS_CLI_NATIVE_ROUTER=native`, and a search for that variable's name in
   the installed files. `preview` shows what a yes looks like.
2. Same output? 13 small `aws s3` commands on each CLI; exit code, stdout and stderr are saved and compared with `pinned`.
3. How fast? 2,000 files of 1 KiB and 3 files of 50 MiB, three rounds, the order rotating, every download checked by sha256.

## Result, 17 Dec 2026: not on Rust yet

2 of 2 on separate GitHub runners ([run 50081988399](https://github.com/Abhimanyu9988/showmerit/actions/runs/50081988399)),
raw output in [`evidence/2026-12-17/`](evidence/2026-12-17/):

- The installer served **2.44.2**, built 16 Dec. Its `aws s3` still ran on Python: it ignored `AWS_CLI_NATIVE_ROUTER`, and its
  times were the same as 2.39.7 (2,000-file upload 4.67 s against 4.62 s, and 3.60 s against 3.62 s).
- So the version number doesn't tell you. The Rust preview calls itself 2.40.0-preview1, which is lower than 2.44.2.
- The preview did the same upload in 1.06 s and 0.83 s.
- All 13 commands gave the same exit code, errors and output on all three, apart from the transfer-rate figure.

Run it: `GH_TOKEN=<any GitHub token> bash check.sh`. Needs Docker. Without a token it runs `pinned` and `latest` only.
No AWS account, no cloud cost.

Limits: a localhost emulator, not Amazon S3, so network distance and throttling are not in these numbers. Linux x86-64,
default transfer client. The preview binary is unsigned and not for production; it only runs inside the container.
