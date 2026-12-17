# AWS CLI v2 from the official installer: is `aws s3` on Rust yet, and what changed?

AWS says its official installers start shipping the Rust `aws s3` commands in late December 2026
([aws/aws-cli#10912](https://github.com/aws/aws-cli/issues/10912)). Our first lab tested the developer preview:
[AWS CLI v2 Rust Preview: aws s3 cp and sync, Native vs Python Path](https://showmerit.com/abhimanyu/articles/aws-cli-v2-rust-preview-s3-cp-sync-native-vs-python/).
This one installs what a reader would install.

Three AWS CLIs side by side in one throwaway Amazon Linux 2023 container, all with default settings, against one
AWS Emulator on localhost:

| Name | What it is |
| --- | --- |
| `pinned` | official installer, version 2.39.7 |
| `latest` | official installer, whatever AWS serves at the time of the run |
| `preview` | the Rust developer preview from the issue (2.40.0-preview1), as a known Rust build |

1. Is Rust inside? `aws s3 cp s3://... -` with `AWS_CLI_NATIVE_ROUTER=native`, and a search for that variable's name in
   the installed files. `preview` shows what a yes looks like.
2. Same output? 13 small `aws s3` commands on each CLI; exit code, stdout and stderr are saved and compared with `pinned`.
3. How fast? 2,000 files of 1 KiB and 3 files of 50 MiB, three rounds, the order rotating, every download checked by sha256.

While `latest` is still the pinned version, its times next to `pinned` show the noise of the runner.

Run it: `GH_TOKEN=<any GitHub token> bash check.sh`. Needs Docker. Without a token it runs `pinned` and `latest` only.
No AWS account, no cloud cost.

Limits: a localhost emulator, not Amazon S3, so network distance and throttling are not in these numbers. Linux x86-64,
default transfer client. The preview binary is unsigned and not for production; it only runs inside the container.
