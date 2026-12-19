---
title: 'Terraform AWS Provider 6.23.0 on AWS Emulator: Why aws_s3_bucket Fails'
description: 'Terraform aws_s3_bucket fails on AWS Emulator with AWS provider 6.23.0 and 6.75.0, and the bucket stays. 6.22.0 worked, and so did a test-only workaround.'
date: '2026-12-08'
linkedin_date: '2026-12-08'
author: Abhimanyu Bajaj
tags:
- terraform
- aws
- aws-emulator
lab_url: https://github.com/Abhimanyu9988/showmerit/tree/main/labs/terraform-aws-s3-bucket-on-aws-emulator-6-22-vs-6-23
evidence_url: https://github.com/Abhimanyu9988/showmerit/tree/main/labs/terraform-aws-s3-bucket-on-aws-emulator-6-22-vs-6-23/evidence
keep_share_image: true
laptop_text: Starts a throwaway Amazon Linux 2023 container, installs AWS Emulator, the AWS CLI and Terraform, applies
  and destroys one S3 bucket with three Terraform AWS provider versions plus one workaround, and deletes the container.
  Free, needs Docker, and took under 3 minutes on a GitHub runner. No AWS account.
linkedin: 'My Terraform test made an S3 bucket. Then it failed anyway.


  AWS Emulator runs AWS services on your laptop, so tests cost nothing. I pointed Terraform at it with one S3 bucket and
  changed the AWS provider version (and a unique bucket name per case). Two runs, same results:

  → provider 6.22.0: apply OK, plan clean, destroy OK

  → provider 6.23.0: apply failed, destroy failed, bucket left behind

  → provider 6.75.0 (newest 6.x the lab found): same as 6.23.0


  Why: in both failing versions the error came from reading the bucket''s tags back through a different AWS API,
  S3 Control. The AWS SDK puts your account ID in front of that API''s host name, so the call went to
  000000000000.127.0.0.1, a name that doesn''t exist. The bucket was made; the tag read failed. (The bug report traces
  the switch to S3 Control to provider 6.23.0.)


  What worked in the lab:

  1. Pin the provider below 6.23.0 for emulator tests.

  2. Or, test-only: point just the S3 Control endpoint at localhost, map the account-ID name to 127.0.0.1, and turn
  TLS checks off. 6.75.0 then applied, planned and destroyed cleanly.

  3. After a failed apply, check for a leftover bucket. terraform destroy hit the same error.


  Full lab, every log and the config:

  https://showmerit.com/abhimanyu/articles/terraform-aws-s3-bucket-on-aws-emulator-6-22-vs-6-23/


  Do you run Terraform tests against an emulator or real AWS?


  #Terraform #AWS #DevOps #InfrastructureAsCode #showmerit'
fix_alert:
  bug: https://github.com/aws/aws-emulator/issues/56
  name: "aws_s3_bucket fails on AWS Emulator with Terraform AWS provider 6.23.0 and later"
  product: AWS Emulator
---

You write a Terraform test, point it at an AWS emulator so it costs nothing, and run `terraform apply`. The S3 bucket
gets created. Then the apply fails anyway, and `terraform destroy` fails with the same error, so the bucket stays.

That's what happened in this lab with AWS Emulator, AWS's new local emulator, and recent Terraform AWS provider versions.
I kept the config to one `aws_s3_bucket` and changed only the provider version (plus a unique bucket name per case, so no
case could trip over another's bucket). **6.22.0 worked. 6.23.0 and the newest
6.x, 6.75.0, failed.** A test-only setup that lets one S3 Control call reach the emulator made 6.75.0 work again.

*Updated 17 December 2026: I ran the same lab on AWS Emulator 1.0.1299, released that day. [The results are the same](#is-the-aws_s3_bucket-error-fixed-in-newer-aws-emulator-versions).*

**TL;DR**
- Tested: AWS Emulator **1.0.1046**, Terraform **v1.17.3**, Terraform AWS provider (`hashicorp/aws`) **6.22.0**,
  **6.23.0** and **6.75.0** (the newest 6.x the lab looked up in the Terraform Registry on 6 Dec 2026), with the client
  settings issue 56 lists from the emulator's docs. Two runs on two separate GitHub runners, identical results.
- **6.22.0:** apply exit 0, a second plan found no changes, destroy exit 0.
- **6.23.0 and 6.75.0:** apply exit 1 with `listing tags for S3 (Simple Storage) Bucket ... S3 Control:
  ListTagsForResource ... request send failed, Get "https://000000000000.127.0.0.1:9297/..."`. The bucket existed
  afterwards. `terraform destroy` failed with the same call, ending `dial tcp: lookup 000000000000.127.0.0.1: no such
  host`, and the bucket was still there.
- **Workaround (test-only):** on 6.75.0, sending only the S3 Control endpoint to `https://localhost:9297`, mapping
  `000000000000.localhost` to 127.0.0.1 and turning TLS verification off gave apply 0, no changes on a second plan,
  destroy 0.
- Not tested: real AWS. Issue 56's reporter says the provider works there; this lab didn't check it.

New to this? Here's a one-minute explainer first: **[What is Terraform? (YouTube Short)](https://youtube.com/shorts/JITXsykSYSQ)**.

## Which Terraform AWS provider version works with AWS Emulator?

For `aws_s3_bucket`, 6.22.0 worked in my lab, and 6.23.0 and 6.75.0 failed. Pin `version = "< 6.23.0"` for emulator tests, or keep 6.75.0 with the [test-only workaround](#the-workaround-that-worked-in-this-lab-test-only). I didn't test other resource types.

## Is the aws_s3_bucket error fixed in newer AWS Emulator versions?

Not in 1.0.1299, released on 17 December 2026. I ran the same four cases on it that day, on two GitHub runners ([run 50120708067](https://github.com/Abhimanyu9988/showmerit/actions/runs/50120708067), [output](https://github.com/Abhimanyu9988/showmerit/tree/main/labs/terraform-aws-s3-bucket-on-aws-emulator-6-22-vs-6-23/evidence/2026-12-17-emulator-1.0.1299)). 6.22.0 worked. 6.23.0 and 6.75.0 failed the apply and the destroy, and left the bucket behind. 6.75.0 with the workaround worked. Every exit code was the same as on 1.0.1046, and 6.75.0 was still the newest 6.x provider.

## Why it matters

AWS Emulator is new: its GitHub repo, [aws/aws-emulator](https://github.com/aws/aws-emulator), opened its first issue on
11 Nov 2026 and had 10,490 stars on 6 Dec. The Terraform AWS provider,
[hashicorp/terraform-provider-aws](https://github.com/hashicorp/terraform-provider-aws), had 11,170 stars the same day. [Issue 56](https://github.com/aws/aws-emulator/issues/56), "S3 Control:
account-ID host prefix makes every Terraform aws_s3_bucket fail with AWS provider >= 6.23.0", had 23 reactions and 6
comments on 6 Dec 2026. Its reporter used emulator 1.0.322. This lab checks the same question on 1.0.1046, the version
the lab's install step got on 6 Dec, and with the newest provider.

## A few words first

- **AWS Emulator** runs AWS services on your own machine; this lab uses its S3. Your code talks to
  `https://127.0.0.1:9297` instead of AWS, with no account and no bill.
- **The Terraform AWS provider** is the plugin that turns Terraform files into AWS API calls. Its version is set in
  `required_providers`.
- **S3 Control** is a separate S3 API, which the failing provider versions called to read the bucket's tags. In these
  runs, and in issue 56, the AWS SDK put the account ID at the front of its host name.

## How the lab works

[`check.sh`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/terraform-aws-s3-bucket-on-aws-emulator-6-22-vs-6-23/check.sh)
starts an Amazon Linux 2023 container, installs AWS Emulator from its RPM, the AWS CLI and Terraform, starts the emulator,
and exports the client settings that issue 56 lists as the ones from the emulator's docs: `AWS_ENDPOINT_URL`,
`AWS_SHARED_CREDENTIALS_FILE`, `AWS_CONFIG_FILE`, `AWS_CA_BUNDLE`, `AWS_DISABLE_HOST_PREFIX_INJECTION=true` and
`AWS_REGION=us-east-1`, plus `AWS_EC2_METADATA_DISABLED=true` (each run log prints all seven).

[`run.sh`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/terraform-aws-s3-bucket-on-aws-emulator-6-22-vs-6-23/run.sh)
then writes this config once per case. In cases 1 to 3 only the version and the bucket name's case number change; case 4
changes the provider block and the container's hosts file, as shown further down:

```hcl
terraform {
  required_providers {
    aws = { source = "hashicorp/aws", version = "= 6.23.0" }
  }
}
provider "aws" {
  s3_use_path_style = true
}
resource "aws_s3_bucket" "b" {
  bucket = "tf-emu-2-7fc208"
}
```

For each case it records the `terraform init` and `terraform apply` exit codes, the first error, whether the bucket exists
afterwards (`aws s3api head-bucket`), a second `terraform plan -detailed-exitcode` when the apply worked, and
`terraform destroy`. Then it removes any leftover bucket with the AWS CLI (`aws s3 rb`) and checks again that it's gone.

GitHub Actions ran it twice, on two separate runners ([run 47651609223](https://github.com/Abhimanyu9988/showmerit/actions/runs/47651609223);
the run logs name runners 1000009113 and 1000009114). Each run log also prints the client settings it ran with.
The GitHub numbers and issue text quoted here were read with the GitHub API on 6 Dec and saved in
[`sources-github-counts.log`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/terraform-aws-s3-bucket-on-aws-emulator-6-22-vs-6-23/evidence/sources-github-counts.log)
and [`sources-issue56.log`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/terraform-aws-s3-bucket-on-aws-emulator-6-22-vs-6-23/evidence/sources-issue56.log).

## What the runs showed

![results.tsv from run 1: case 1 provider 6.22.0 apply 0, plan again 0, destroy 0, nothing left; cases 2 and 3, 6.23.0 and 6.75.0, apply 1, bucket exists yes, destroy 1, left over yes; case 4, 6.75.0 with the S3 Control endpoint workaround, apply 0, plan again 0, destroy 0](/abhimanyu/articles/terraform-aws-s3-bucket-on-aws-emulator-6-22-vs-6-23/summary.png)

| Case | Provider | Apply | Bucket exists after apply | Second plan | Destroy | Bucket left after destroy |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | 6.22.0 | 0 | yes | 0 (no changes) | 0 | no |
| 2 | 6.23.0 | 1 | yes | not run | 1 | yes |
| 3 | 6.75.0 | 1 | yes | not run | 1 | yes |
| 4 | 6.75.0 + S3 Control workaround | 0 | yes | 0 (no changes) | 0 | no |

Run 2 gave the same values in every column ([run 1](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/terraform-aws-s3-bucket-on-aws-emulator-6-22-vs-6-23/evidence/run1/results.tsv),
[run 2](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/terraform-aws-s3-bucket-on-aws-emulator-6-22-vs-6-23/evidence/run2/results.tsv)).

Here is the end of the failed apply with 6.23.0:

![case2-apply.log from run 1: aws_s3_bucket.b: Creating..., then Error: listing tags for S3 (Simple Storage) Bucket (tf-emu-2-7fc208): operation error S3 Control: ListTagsForResource, request send failed, Get https://000000000000.127.0.0.1:9297/v20180820/tags/...](/abhimanyu/articles/terraform-aws-s3-bucket-on-aws-emulator-6-22-vs-6-23/error.png)

## Why 6.23.0 is different

The error names the call: **S3 Control `ListTagsForResource`**. The bucket itself was created, as `head-bucket` showed in
both runs. The step that failed was reading the bucket's tags back.

Issue 56 traces this to provider [PR 45251](https://github.com/hashicorp/terraform-provider-aws/pull/45251), released in
6.23.0, which makes `aws_s3_bucket` read and update tags through the S3 Control tagging APIs instead of
`GetBucketTagging`. The SDK put the account ID at the front of the S3 Control host name, so with the emulator's endpoint the request
went to `000000000000.127.0.0.1:9297`. That name doesn't resolve: the destroy error in the run log ends with
`dial tcp: lookup 000000000000.127.0.0.1: no such host`, and the provider's debug log shows the request with no response.

`AWS_DISABLE_HOST_PREFIX_INJECTION=true` was set in every case and didn't stop it. The URL in the error still starts with
`000000000000.`, as issue 56 also reports.

The emulator's account ID is `000000000000` (the `account:` line in the [run log](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/terraform-aws-s3-bucket-on-aws-emulator-6-22-vs-6-23/evidence/run1/run.log)).

## The workaround that worked in this lab (test-only)

Case 4 kept the newest provider and made three test-only changes together: the S3 Control endpoint, an `/etc/hosts`
entry, and TLS verification turned off. The endpoint alone wasn't tested:

```hcl
provider "aws" {
  s3_use_path_style = true
  insecure = true            # test-only: the emulator's certificate doesn't cover the account-ID name
  endpoints {
    s3control = "https://localhost:9297"
  }
}
```

plus one line in the container's `/etc/hosts`:

```text
127.0.0.1 000000000000.localhost
```

The SDK still put the account ID in front, but now `000000000000.localhost` pointed at the emulator. The provider's debug
log (`TF_LOG=DEBUG`, summarised in the run log) shows one S3 Control `ListTagsForResource` request to
`https://000000000000.localhost:9297/v20180820/tags/...` and one response to it, in both runs. Then the apply finished,
a second plan found no changes, and the destroy removed the bucket. With 6.23.0 and 6.75.0 unchanged (cases 2 and 3) the
same log shows the request to `000000000000.127.0.0.1` and no response.

`insecure = true` is there because the account-ID host name doesn't match the emulator's certificate, which covers only `localhost` and `127.0.0.1`, as the title of [issue 23](https://github.com/aws/aws-emulator/issues/23) says.
It tells the provider to skip TLS certificate checks, so keep it in a file or provider block you only use against the
local emulator, and never against AWS.

## What you can do now

- **Pin the provider for emulator tests.** `version = "< 6.23.0"` is the workaround issue 56 gives. In this lab 6.22.0
  applied, planned and destroyed cleanly in 2 of 2 runs.
- **Or keep the newest provider with the test-only S3 Control setup above.** It worked on 6.75.0 in 2 of 2 runs.
- **After a failed apply, look for a leftover bucket.** With 6.23.0 and 6.75.0 the bucket existed and `terraform
  destroy` failed with the same error. `aws s3 rb s3://<bucket>` against the emulator removed it, and
  `head-bucket` found nothing afterwards, in both runs. AWS is also moving `aws s3 cp` and `sync` to Rust,
  and I timed the [AWS CLI v2 Rust preview](https://showmerit.com/abhimanyu/articles/aws-cli-v2-rust-preview-s3-cp-sync-native-vs-python/) on AWS Emulator.
- **Follow [issue 56](https://github.com/aws/aws-emulator/issues/56)** for a fix in the emulator itself. It was still
  open on 17 December 2026.
- **Running the emulator as its own container?** With certificate checks on, calling it by service name fails
  too, for a different reason. I tested
  [five Docker Compose setups for AWS Emulator](https://showmerit.com/abhimanyu/articles/aws-emulator-docker-compose-service-name-tls/).

## Try it yourself

```bash
git clone https://github.com/Abhimanyu9988/showmerit
cd showmerit/labs/terraform-aws-s3-bucket-on-aws-emulator-6-22-vs-6-23
bash check.sh
```

Needs Docker. Your results land in `evidence/local/`: `run.log`, `results.tsv` and each case's apply log. To pin the
versions: `TF_VERSION=1.17.3 AWS_LATEST=6.75.0 bash check.sh`.

## What this lab didn't test

- Real AWS. This run didn't touch AWS, so the provider's behaviour there is the reporter's claim in issue 56, not a
  result of this lab.
- Provider versions between 6.23.0 and 6.75.0, the 5.x line, or OpenTofu.
- Buckets with tags, or any other resource type.
- Emulator versions other than 1.0.1046 and 1.0.1299, and the emulator's Docker image or macOS package. This lab used the Linux RPM in an Amazon Linux 2023 container.

## Every file in this lab

- [`README.md`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/terraform-aws-s3-bucket-on-aws-emulator-6-22-vs-6-23/README.md)
- [`check.sh`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/terraform-aws-s3-bucket-on-aws-emulator-6-22-vs-6-23/check.sh)
- [`run.sh`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/terraform-aws-s3-bucket-on-aws-emulator-6-22-vs-6-23/run.sh)
- [`evidence/`](https://github.com/Abhimanyu9988/showmerit/tree/main/labs/terraform-aws-s3-bucket-on-aws-emulator-6-22-vs-6-23/evidence): the raw output of both runs

## Sources

- [aws/aws-emulator issue 56: S3 Control account-ID host prefix and aws_s3_bucket on provider >= 6.23.0](https://github.com/aws/aws-emulator/issues/56)
- [aws/aws-emulator issue 23: certificate covers only localhost and 127.0.0.1](https://github.com/aws/aws-emulator/issues/23)
- [hashicorp/terraform-provider-aws PR 45251](https://github.com/hashicorp/terraform-provider-aws/pull/45251)
- [Terraform AWS provider on the Terraform Registry](https://registry.terraform.io/providers/hashicorp/aws/latest)
- [aws/aws-emulator on GitHub](https://github.com/aws/aws-emulator)
