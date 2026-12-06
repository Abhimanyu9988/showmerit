# Terraform aws_s3_bucket on AWS Emulator: hashicorp/aws 6.22.0 vs 6.23.0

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
- `evidence/run1`, `evidence/run2`: two runs on two separate GitHub runners (`lab-docker.yml`).

Case 4 turns TLS verification off (`insecure = true`) and adds an `/etc/hosts` entry inside the throwaway container. It
is for a local emulator only; never use `insecure = true` against AWS.

Related report: aws/aws-emulator issue 56.
