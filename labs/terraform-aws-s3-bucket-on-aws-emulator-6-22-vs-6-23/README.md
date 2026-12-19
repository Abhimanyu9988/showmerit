# Terraform aws_s3_bucket on AWS Emulator: hashicorp/aws 6.22.0 vs 6.23.0

Read the write-up: [Terraform AWS Provider 6.23.0 on AWS Emulator: Why aws_s3_bucket Fails](https://showmerit.com/abhimanyu/articles/terraform-aws-s3-bucket-on-aws-emulator-6-22-vs-6-23/)

One Terraform config with one `aws_s3_bucket`, applied against AWS Emulator with the client settings its docs give.
The only thing that changes between cases is the `hashicorp/aws` provider version: 6.22.0, 6.23.0 (the release that
moved bucket tag reads to the S3 Control API) and the newest 6.x. Case 4 tries one test-only workaround on the newest
provider.

Each case records: `terraform init` exit, `terraform apply` exit and its first error, whether the bucket exists
afterwards (`aws s3api head-bucket`), a second `terraform plan -detailed-exitcode` when the apply worked, and
`terraform destroy`.

## Run it

```bash
git clone https://github.com/Abhimanyu9988/showmerit && cd showmerit/labs/terraform-aws-s3-bucket-on-aws-emulator-6-22-vs-6-23
bash check.sh                          # needs Docker; results in evidence/local/results.tsv
TF_VERSION=1.14.0 AWS_LATEST=6.30.0 bash check.sh   # optional: pin Terraform and the "newest" provider
```

No AWS account and no cloud cost: everything runs in a throwaway Amazon Linux 2023 container.

## Files

- `check.sh`: starts the container, installs AWS Emulator (RPM from downloads.aws.com), the AWS CLI and Terraform, starts the emulator, runs `run.sh`.
- `run.sh`: the four cases. Writes `run.log`, `results.tsv` and each case's `apply.log`.
- `evidence/run1`, `evidence/run2`: two runs on two separate GitHub runners (`lab-docker.yml`, run 47651609223). `run1-check.log` and `run2-check.log` are copies of each run's `run.log` at the top level, where the review panel reads them.
- `evidence/sources.log`: the GitHub API answers (stars, issue 56 and 23 text and counts) the article quotes, read 6 Dec 2026.

## Results (2 of 2 runs identical)

| Case | Provider | Apply | Bucket after apply | Second plan | Destroy | Bucket left |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | 6.22.0 | 0 | yes | 0 | 0 | no |
| 2 | 6.23.0 | 1 | yes | - | 1 | yes |
| 3 | 6.75.0 | 1 | yes | - | 1 | yes |
| 4 | 6.75.0 + S3 Control endpoint workaround | 0 | yes | 0 | 0 | no |

AWS Emulator 1.0.1046, Terraform v1.17.3. Cases 2 and 3 failed on `S3 Control: ListTagsForResource` to `https://000000000000.127.0.0.1:9297/...` (no such host).

Run again on 17 December 2026 on AWS Emulator 1.0.1299, released that day, with the same Terraform and provider versions:
every exit code the same, 2 of 2 runs ([run 50120708067](https://github.com/Abhimanyu9988/showmerit/actions/runs/50120708067), `evidence/2026-12-17-emulator-1.0.1299/`).

And on 19 December 2026 on 1.0.1320, the newest that day, four times: every exit code the same, 4 of 4
([run 50428257978](https://github.com/Abhimanyu9988/showmerit/actions/runs/50428257978) and
[run 50428722085](https://github.com/Abhimanyu9988/showmerit/actions/runs/50428722085), `evidence/2026-12-19-emulator-1.0.1320/`).
One log line did differ. In case 4 the provider's debug log shows the S3 Control request in all four, but the response only in
two of them. The apply, the second plan and the destroy worked in all four. We don't know why the line is missing; in the
earlier runs on 1.0.1046 and 1.0.1299 it was always there.

Case 4 turns TLS verification off (`insecure = true`) and adds an `/etc/hosts` entry inside the throwaway container. It
is for a local emulator only; never use `insecure = true` against AWS.

Related report: aws/aws-emulator issue 56.
