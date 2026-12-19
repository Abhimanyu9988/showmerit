# AWS Emulator in Docker Compose: calling https://aws:9297 by service name

Read the write-up: [AWS Emulator in Docker Compose: Why https://aws:9297 Fails, What Works](https://showmerit.com/abhimanyu/articles/aws-emulator-docker-compose-service-name-tls/)

AWS Emulator runs as its own Compose service named `aws`, and a separate test container calls it the ways people try
in [aws/aws-emulator#23](https://github.com/aws/aws-emulator/issues/23). The emulator's folder (`ca.pem`, credentials,
client config) is shared with the clients through a named volume. Every case makes the same 15 calls: `curl` on the
health URL, then S3 create-bucket, put-object, get-object (bytes compared), a presigned GET, and SQS create-queue,
send-message and receive-message (body compared), with AWS CLI v2 and again with boto3.

| Case | Emulator start | Client | Endpoint | TLS check |
| --- | --- | --- | --- | --- |
| A | `aws-emulator` (default bind 127.0.0.1) | own container | `https://aws:9297` | on, `ca.pem` trusted |
| B | `aws-emulator` | `network_mode: "service:aws"` | `https://127.0.0.1:9297` | on, `ca.pem` trusted |
| C | `aws-emulator` + `socat` front on port 4566 (the workaround in #23) | own container | `http://aws:4566` | plain HTTP between containers |
| D | `aws-emulator --bind 0.0.0.0` | own container | `https://aws:9297` | on, `ca.pem` trusted |
| E | `aws-emulator --bind 0.0.0.0` | own container | `https://aws:9297` | off (`--no-verify-ssl`, `verify=False`); not recommended |

It also restarts the emulator container on the same volume and compares the `ca.pem` sha256 before and after, and saves
`aws-emulator --help`, the listening sockets and the certificate's subject alternative names.

## Run it

```bash
git clone https://github.com/Abhimanyu9988/showmerit && cd showmerit/labs/aws-emulator-docker-compose-service-name-tls
bash check.sh      # needs Docker with Compose v2; results in evidence/local/results.tsv and run.log
```

No AWS account and no cloud cost. About a minute after the images are built.

## Files

- `compose.yaml`: the `aws` service, the `client` service on the Compose network, and `client-ns` in the emulator's network namespace; the `emu` volume.
- `Dockerfile.emulator`: Amazon Linux 2023 with the AWS Emulator RPM from downloads.aws.com (plus `socat` for case C, `openssl` and `iproute` for the evidence).
- `Dockerfile.client`: Amazon Linux 2023 with AWS CLI v2 (`awscli-2`) and boto3.
- `check.sh`: builds, starts the emulator, runs the cases in the order A, B, C, restart, D, E, prints the results.
- `ops.sh`, `ops_boto3.py`: the 15 calls, run inside the client container.
- `evidence/run1`, `evidence/run2`: two runs on two separate GitHub runners (`lab-docker.yml`, run 48304834867). `run1-check.log` and `run2-check.log` are trimmed copies of each `run.log` at the top level, where the review panel reads them.

## Results (2 of 2 runs the same; AWS Emulator 1.0.1166, AWS CLI 2.38.0, boto3 1.42.97)

| Case | Calls that worked | What failed |
| --- | --- | --- |
| A, service name, default bind | 0 of 15 | `Could not connect to the endpoint URL` (the emulator listens on 127.0.0.1:9297 only) |
| B, `network_mode: service:aws` | 15 of 15 | |
| C, socat front | 15 of 15 | |
| D, service name, `--bind 0.0.0.0` | 0 of 15 | `SSL validation failed ... hostname 'aws' doesn't match either of 'localhost', '127.0.0.1', '0:0:0:0:0:0:0:1'` |
| E, `--bind 0.0.0.0`, TLS check off | 15 of 15 | (works, but turns off certificate checks) |

The `ca.pem` sha256 changed on the restart in both runs. SQS `create-queue` returned a queue URL on
`https://127.0.0.1:9297` in every case, and send and receive still worked through `aws:4566` and `aws:9297`.

Run again on 17 December 2026 on AWS Emulator 1.0.1299, released that day: all 75 exit codes the same, 2 of 2 runs
([run 50119856560](https://github.com/Abhimanyu9988/showmerit/actions/runs/50119856560), `evidence/2026-12-17-emulator-1.0.1299/`).

And on 19 December 2026 on 1.0.1320, the newest that day: all 75 exit codes the same again, 2 of 2 runs
([run 50428256358](https://github.com/Abhimanyu9988/showmerit/actions/runs/50428256358), `evidence/2026-12-19-emulator-1.0.1320/`).

Limits: three emulator versions, Linux x86-64 runners, AWS CLI v2 and boto3 only (other SDKs and Java's trust store not
tested), and two services (S3 and SQS) of the many the emulator serves.
