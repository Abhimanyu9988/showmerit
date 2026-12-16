# Reply check: aws/aws-emulator#56

Reruns the issue's case (one `aws_s3_bucket`, AWS provider 6.22.0, 6.23.0, 6.73.0 and the newest 6.x) on the newest
AWS Emulator build, then the test-only workaround from
[the published article](https://showmerit.com/abhimanyu/articles/terraform-aws-s3-bucket-on-aws-emulator-6-22-vs-6-23/)
on the three failing versions. `bash check.sh` needs Docker and no AWS account.
