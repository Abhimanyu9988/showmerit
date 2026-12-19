---
title: 'AWS Emulator in Docker Compose: Why https://aws:9297 Fails, What Works'
description: 'AWS Emulator in Docker Compose: https://aws:9297 failed 15 of 15 checks. network_mode "service:aws" passed all 15 with TLS checks on.'
date: '2026-12-15'
linkedin_date: '2026-12-15'
author: Abhimanyu Bajaj
tags:
- aws
- aws-emulator
- docker
- testing
lab_url: https://github.com/Abhimanyu9988/showmerit/tree/main/labs/aws-emulator-docker-compose-service-name-tls
evidence_url: https://github.com/Abhimanyu9988/showmerit/tree/main/labs/aws-emulator-docker-compose-service-name-tls/evidence
keep_share_image: true
laptop_text: Builds two Amazon Linux 2023 images (AWS Emulator, and a client with AWS CLI v2 and boto3), starts the
  emulator as a Docker Compose service named aws, and runs the same 15 S3, SQS and health checks in five setups, then removes
  everything. Free, no AWS account. Needs Docker with Compose v2; about a minute once the images are built.
linkedin: |-
  AWS Emulator in Docker Compose: https://aws:9297 fails.
  With TLS checks on: 0 of 15 by default, 0 of 15 with --bind 0.0.0.0.

  The layout
  AWS Emulator as one Compose service, aws. Tests in a second container call https://aws:9297, the emulator's CA shared through a volume. The same 15 checks every time: a health check, then with AWS CLI v2 and again with boto3, S3 create-bucket, put, get and a presigned GET, and SQS create-queue, send and receive.

  Why it fails twice
  ↳ By default the emulator listens on 127.0.0.1 only. From another container: "Could not connect".
  ↳ With --bind 0.0.0.0 it's reachable, but the certificate only names localhost, 127.0.0.1 and ::1: "hostname 'aws' doesn't match".

  What worked
  1. network_mode: "service:aws" on the test container, endpoint https://127.0.0.1:9297. 15 of 15, certificate checks on.
  2. A socat front inside the emulator container, endpoint http://aws:4566. 15 of 15, but over plain HTTP, and socat skips its own certificate check (verify=0).

  TLS verification off also passed 15 of 15. Keep that out of test code.

  Also: the CA certificate changed when I restarted the emulator (both runs), so share it at run time; don't bake it into an image.

  AWS Emulator 1.0.1166, 2 GitHub runners, same result on both.

  Which layout do your integration tests use: Compose, CI service containers or Testcontainers?

  Full lab, compose file and logs: https://showmerit.com/abhimanyu/articles/aws-emulator-docker-compose-service-name-tls/

  #AWS #Docker #Testing #showmerit
fix_alert:
  bug: https://github.com/aws/aws-emulator/issues/23
  name: "AWS Emulator's certificate doesn't cover service names like aws"
  product: AWS Emulator
---
If your integration tests run in Docker Compose, the natural way to add AWS Emulator is as one more service, say
`aws`, with the test container calling `https://aws:9297`. That is the layout in
[aws/aws-emulator issue 23](https://github.com/aws/aws-emulator/issues/23), which 23 people had +1'd by 9 Dec 2026, and
its reporter says the workarounds this layout needs are why their team hasn't adopted the emulator yet.

I wanted to know what actually happens in that layout on AWS Emulator 1.0.1166, and which setups work without turning off
certificate checks. So I ran the same 15 checks in five setups.

*Updated 17 December 2026: I ran the same lab on AWS Emulator 1.0.1299, released that day. [Nothing changed](#has-a-newer-aws-emulator-version-fixed-this): the same setups work, and the same ones fail.*

**On AWS Emulator 1.0.1166, with certificate checks on, calling `https://aws:9297` from another container failed all 15
checks, for two different
reasons in a row.** By default the emulator listens on 127.0.0.1 only, so nothing answers on `aws:9297`. Started with
`--bind 0.0.0.0` it answers, but its certificate names only `localhost`, `127.0.0.1` and `::1`, so every call fails the
hostname check. Putting the test container in the emulator's network namespace passed 15 of 15 with certificate checks
on. The socat front from the issue also passed 15 of 15, over plain HTTP between the containers.

**TL;DR**
- **Default start:** `https://aws:9297` → 0 of 15. `Could not connect to the endpoint URL`; the emulator listens on
  `127.0.0.1:9297` only (`aws-emulator --help`: "Default: 127.0.0.1").
- **`aws-emulator --bind 0.0.0.0`:** reachable, still 0 of 15:
  `SSL validation failed ... hostname 'aws' doesn't match either of 'localhost', '127.0.0.1', '0:0:0:0:0:0:0:1'`.
- **Worked with certificate checks on:** `network_mode: "service:aws"` plus `https://127.0.0.1:9297` (15 of 15).
- **Also worked, without TLS between the containers:** a `socat` front at `http://aws:4566` (15 of 15); socat's own hop
  to the emulator runs with `verify=0`.
- **TLS verification off** also passed 15 of 15. It works around the name check by not checking certificates at all.
- **The CA certificate changed on a restart** of the emulator container, even on the same volume.
- **Setup:** AWS Emulator **1.0.1166** (released 9 Dec 2026), AWS CLI **2.38.0**, boto3 **1.42.97**, Amazon Linux 2023
  images, Docker Compose, two GitHub runners, same results on both.

New to this? Here's a one-minute explainer first: **[What is localhost? (YouTube Short)](https://youtube.com/shorts/p6rbugMof5U)**.

## Which setup to use on 1.0.1166

- **Simplest, no extra package: put the test container in the emulator's network namespace.** Add
  `network_mode: "service:aws"` to the test service and use `https://127.0.0.1:9297` with the shared `ca.pem`. The
  certificate matches `127.0.0.1`, so nothing is turned off.
- **If the test container must keep its own network: a socat front.** Run
  `socat TCP-LISTEN:4566,fork,reuseaddr OPENSSL:127.0.0.1:9297,verify=0` inside the emulator container and call
  `http://aws:4566`. Traffic between the containers is then plain HTTP, and socat skips the check on its own loopback
  hop, so keep it to a private test network. It needs `socat` in the image.
- **Share `ca.pem` at run time.** The certificate changed across a container restart in both runs, so a copy baked into
  a test image goes stale. In case B the client read it from the `emu` volume (the emulator's `/root/.aws/emulator`, mounted at `/emu`).
- **Keep TLS verification on in test code.** `--no-verify-ssl` or `verify=False` made the calls pass, and would also
  hide a real certificate problem if the same code ever points somewhere else.

## How do I call AWS Emulator from another container in Docker Compose?

Add `network_mode: "service:aws"` to the test service, where `aws` is the emulator's service name, and call `https://127.0.0.1:9297` with the emulator's `ca.pem` trusted. That passed 15 of 15 checks on both versions I tested, with certificate checks on. The [Compose file](#try-it-yourself) is further down.

## Has a newer AWS Emulator version fixed this?

Not in 1.0.1299, released on 17 December 2026. I ran the same 75 checks on it that day, on two GitHub runners ([run 50119856560](https://github.com/Abhimanyu9988/showmerit/actions/runs/50119856560), [output](https://github.com/Abhimanyu9988/showmerit/tree/main/labs/aws-emulator-docker-compose-service-name-tls/evidence/2026-12-17-emulator-1.0.1299)), and each check passed or failed exactly as it did on 1.0.1166.

| Setup | 1.0.1166 (9 Dec) | 1.0.1299 (17 Dec) |
|---|---|---|
| A: `https://aws:9297`, default start | 0 of 15 | 0 of 15 |
| B: `network_mode: "service:aws"`, `https://127.0.0.1:9297` | 15 of 15 | 15 of 15 |
| C: socat front, `http://aws:4566` | 15 of 15 | 15 of 15 |
| D: `https://aws:9297`, `--bind 0.0.0.0` | 0 of 15 | 0 of 15 |
| E: same as D, TLS verification off | 15 of 15 | 15 of 15 |

`aws-emulator --help` lists the same options, so there is still none for the certificate. The certificate still names only `localhost`, `127.0.0.1` and `::1`, and `ca.pem` still changes when the container restarts. [Issue 23](https://github.com/aws/aws-emulator/issues/23) was still open on 17 December.

If your tests use Terraform, there is a second problem to know about: [aws_s3_bucket fails on AWS Emulator with Terraform AWS provider 6.23.0](https://showmerit.com/abhimanyu/articles/terraform-aws-s3-bucket-on-aws-emulator-6-22-vs-6-23/), because of an account-ID host name.

## Why it matters

[aws/aws-emulator](https://github.com/aws/aws-emulator) runs AWS services on your own machine with no account and no
bill; on 9 Dec 2026 it had 10,783 stars. [Issue 23](https://github.com/aws/aws-emulator/issues/23) (23 reactions, 10
comments, open, labelled "feature request") describes the exact layout: "The test container and the emulator are
separate services on one Compose network, and the test container reaches the emulator by its service name, for example
`https://aws:9297`." It names GitHub Actions service containers, Compose, Kubernetes sidecars and Testcontainers as
working the same way. Related requests: an official container image
([#14](https://github.com/aws/aws-emulator/issues/14), 54 reactions) and an official GitHub Action
([#723](https://github.com/aws/aws-emulator/issues/723), 6 reactions).

The issue asks for one of three things: extra names in the certificate, a certificate loaded from files, or plain HTTP
on the bound address. `aws-emulator --help` in 1.0.1166 lists `--bind`, `--port`, `--telemetry`, `--auth` and
`--idle-timeout`, and none of the three, so this lab measures what works with the options in that version.

## A few words first

- **Service name.** In Docker Compose every service is reachable from the others by its name, so a service called `aws`
  is `aws` on the network.
- **Bind address.** Which network address a server listens on. `127.0.0.1` means only programs inside the same
  container (strictly, the same network namespace) can connect; `0.0.0.0` means any address the container has.
- **Subject alternative names (SANs).** The host names and IPs a TLS certificate is valid for. A client that checks
  certificates refuses a server whose certificate doesn't list the name it called.
- **`ca.pem`.** The emulator makes its own certificate authority and writes it to `~/.aws/emulator/9297/ca.pem`, next to
  its credentials and a client config file. Clients trust it with `AWS_CA_BUNDLE`.

## How the lab works

[`compose.yaml`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/aws-emulator-docker-compose-service-name-tls/compose.yaml)
has three services. `aws` runs AWS Emulator, installed from its RPM in Amazon Linux 2023, with a named volume `emu` on
`/root/.aws/emulator`. `client` is a separate container on the Compose network with AWS CLI v2 and boto3, and mounts the
same volume read-only at `/emu`. `client-ns` is the same image with `network_mode: "service:aws"`.

The client uses the emulator's own files: `AWS_CA_BUNDLE=/emu/9297/ca.pem`, `AWS_SHARED_CREDENTIALS_FILE`, and a copy of
its config file with one setting added, S3 path-style addressing (a host name like `bucket.aws` would not resolve on a
Compose network). Between cases, the endpoint, the client service (B), the emulator's start command (D and E) and the
TLS check (E) change, as the table below shows.

[`ops.sh`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/aws-emulator-docker-compose-service-name-tls/ops.sh)
and [`ops_boto3.py`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/aws-emulator-docker-compose-service-name-tls/ops_boto3.py)
make the same 15 checks in each case: `curl` on `/__admin/health`; then with AWS CLI v2, and again with boto3, S3
create-bucket, put-object, get-object (bytes compared), a presigned GET (fetched with `curl` or `urllib`, bytes
compared), and SQS create-queue, send-message and receive-message (body compared). A check counts only if it exits 0
and its comparison passes.

[`check.sh`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/aws-emulator-docker-compose-service-name-tls/check.sh)
runs the cases in this order:

```text
A  client     https://aws:9297        default start           CA trusted
B  client-ns  https://127.0.0.1:9297  default start           CA trusted
C  client     http://aws:4566         + socat front           plain HTTP between containers
   restart the emulator container on the same volume, compare ca.pem sha256
D  client     https://aws:9297        aws-emulator --bind 0.0.0.0   CA trusted
E  client     https://aws:9297        aws-emulator --bind 0.0.0.0   TLS verification off
```

It also saves `aws-emulator --help`, the listening sockets and the certificate's SANs, read with `openssl`. GitHub
Actions ran it twice on two separate runners
([run 48304834867](https://github.com/Abhimanyu9988/showmerit/actions/runs/48304834867)).

## What the runs showed

![Calls that worked out of 15 for each of five setups, run 1 and run 2, with the first error, from evidence/run1 and run2 results.tsv](/abhimanyu/articles/aws-emulator-docker-compose-service-name-tls/summary.png)

Both runs gave the same result for every call.

**A, default start.** The emulator container listened on `127.0.0.1:9297` only (`ss -ltn`). From the client, `curl`
got `Failed to connect to aws:9297 ... Could not connect to server`, AWS CLI and boto3 got
`Could not connect to the endpoint URL: "https://aws:9297/..."`. The name `aws` resolved (to 172.18.0.2 on the Compose
network); nothing was listening on that address. This step comes before the certificate problem the issue describes.

**B, `network_mode: "service:aws"`.** All 15 passed with `ca.pem` trusted. Inside the emulator's namespace,
`127.0.0.1` is the emulator, and the certificate lists `127.0.0.1`.

**C, socat front.** With `socat` listening on `0.0.0.0:4566` and forwarding to `127.0.0.1:9297` over TLS, all 15 passed
against `http://aws:4566`. The presigned URL came back on host `aws:4566`, and its GET worked.

**D, `--bind 0.0.0.0`.** The emulator now listened on `0.0.0.0:9297` and logged its own note: "the emulator listens on
0.0.0.0, port 9297, so other machines on your network can reach it ... This is expected in a container." Every call
reached it and failed the certificate check:

```text
curl: (60) SSL: no alternative certificate subject name matches target hostname 'aws'
aws: [ERROR]: SSL validation failed for https://aws:9297/b-d-cli ("hostname 'aws' doesn't match either of 'localhost', '127.0.0.1', '0:0:0:0:0:0:0:1'",)
SSLError: SSL validation failed for https://aws:9297/b-d-boto3 (... same ...)
```

The certificate's SANs were the same after `--bind 0.0.0.0` as before: `DNS:localhost, IP Address:127.0.0.1, IP
Address:0:0:0:0:0:0:0:1`.

**E, `--bind 0.0.0.0` with TLS verification off.** All 15 passed.

**Restart.** The `ca.pem` sha256 changed when the container restarted on the same volume, in both runs (for example
`567d40488989f631` → `49529b916316120b` in run 1). The lab compared one restart per run.

**One detail in SQS.** `create-queue` returned a queue URL on `https://127.0.0.1:9297/000000000000/...` in every case where it ran (B, C and E),
including through `aws:4566` and `aws:9297`. With AWS CLI 2.38.0 and boto3 1.42.97, send and receive still worked with
that URL passed as `QueueUrl`, through the endpoint each case configured. If your code reads the host out of a queue
URL, check it in this layout.

## Try it yourself

```bash
git clone https://github.com/Abhimanyu9988/showmerit
cd showmerit/labs/aws-emulator-docker-compose-service-name-tls
bash check.sh
```

Needs Docker with Compose v2. Results land in `evidence/local/`: `results.tsv` (one line per call), `run.log`,
`emulator-help.txt` and the certificate's SANs at each start.

The working setup B as one Compose file. The services come from the lab's `compose.yaml`; the three environment
variables are the ones the lab's `ops.sh` exports in the test container:

```yaml
services:
  aws:
    build: { context: ., dockerfile: Dockerfile.emulator }   # AWS Emulator RPM in Amazon Linux 2023
    volumes: [ "emu:/root/.aws/emulator" ]
  tests:
    image: your-test-image
    network_mode: "service:aws"
    volumes: [ "emu:/emu:ro" ]
    environment:
      AWS_ENDPOINT_URL: https://127.0.0.1:9297
      AWS_CA_BUNDLE: /emu/9297/ca.pem
      AWS_SHARED_CREDENTIALS_FILE: /emu/9297/emulator_credentials
volumes:
  emu: {}
```

In the lab, the test service also waits for the emulator's health check, uses the emulator's config file, and sets
`AWS_REGION` and S3 path-style addressing; the full files are linked below.

## What this lab didn't test

- Other SDKs (Java's trust store, Go, JavaScript) and Testcontainers. Only `curl`, AWS CLI v2 and boto3.
- Services other than S3 and SQS.
- GitHub Actions service containers and Kubernetes sidecars, which the issue groups with Compose.
- Emulator versions other than 1.0.1166 and 1.0.1299, macOS and ARM64. Check `aws-emulator --help` on newer versions
  for certificate options.
- A reverse proxy other than socat, and a proxy that terminates TLS with its own certificate for `aws`.

## Every file in this lab

- [`README.md`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/aws-emulator-docker-compose-service-name-tls/README.md)
- [`compose.yaml`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/aws-emulator-docker-compose-service-name-tls/compose.yaml)
- [`Dockerfile.emulator`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/aws-emulator-docker-compose-service-name-tls/Dockerfile.emulator)
- [`Dockerfile.client`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/aws-emulator-docker-compose-service-name-tls/Dockerfile.client)
- [`check.sh`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/aws-emulator-docker-compose-service-name-tls/check.sh)
- [`ops.sh`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/aws-emulator-docker-compose-service-name-tls/ops.sh)
- [`ops_boto3.py`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/aws-emulator-docker-compose-service-name-tls/ops_boto3.py)
- [`evidence/`](https://github.com/Abhimanyu9988/showmerit/tree/main/labs/aws-emulator-docker-compose-service-name-tls/evidence): both runs' logs, results tables, `aws-emulator --help` and certificate SANs

## Sources

- [aws/aws-emulator issue 23: Containers can't reach the emulator by service name](https://github.com/aws/aws-emulator/issues/23)
- [aws/aws-emulator issue 14: official prebuilt container image](https://github.com/aws/aws-emulator/issues/14)
- [aws/aws-emulator issue 723: official GitHub Action](https://github.com/aws/aws-emulator/issues/723)
- [aws/aws-emulator on GitHub](https://github.com/aws/aws-emulator)
