---
title: 'AWS Emulator "SSL validation failed"? Check Your Upload Size'
description: 'On AWS Emulator, one S3 upload of 16 MiB or more usually fails with an SSL error, not a size error. aws s3 cp gets a 64 MiB file through.'
date: '2027-12-31'
author: Abhimanyu Bajaj
tags:
- aws
- aws-emulator
- s3
- sqs
- testing
lab_url: https://github.com/Abhimanyu9988/showmerit/tree/main/labs/aws-emulator-s3-limits-retested
evidence_url: https://github.com/Abhimanyu9988/showmerit/tree/main/labs/aws-emulator-s3-limits-retested/evidence
laptop_text: Starts a throwaway Amazon Linux 2023 container with AWS CLI v2 and AWS Emulator from its latest-release RPM link, runs the size
  and count cases from four emulator issues (S3 PutObject sizes, bytes per bucket and in total, object counts, SQS
  backlog), then deletes the container. Free, no AWS account. Needs Docker; about 8 minutes, and about 1 GiB of test files
  inside the container.
---

I uploaded a 20 MiB file to [AWS Emulator](https://github.com/aws/aws-emulator) with `aws s3api put-object`, and got this:

```text
aws: [ERROR]: SSL validation failed for https://127.0.0.1:9297/<bucket>/20m [SYS] unknown error (_ssl.c:2509)
```

You'd start checking certificates. Don't. The same certificate works for every smaller file. The file is too big for one request.

**Use `aws s3 cp` instead.** It splits a big file into parts, and my 64 MiB file went up and came back byte for byte:

```bash
aws s3 cp 64m.bin s3://my-bucket/64m.bin
```

I only tried that with the CLI, not with an SDK's upload manager.

## Where exactly is the edge?

16 MiB for a single `PutObject`, and the CLI's checksum setting moves it by a few bytes:

| CLI checksum setting | Biggest file that went through |
| --- | --- |
| default | 16,777,013 bytes |
| `AWS_REQUEST_CHECKSUM_CALCULATION=when_required` | 16,777,216 bytes, exactly 16 MiB |

By default the CLI wraps the file in a little extra framing for the checksum. 203 bytes, as far as I can tell from those two numbers. So a file of exactly 16 MiB fails with
the default setting and works with the other one.

[The report about this limit](https://github.com/aws/aws-emulator/issues/67) got a clear `413 Request Entity Too Large`. I saw that once in 30 refused uploads on 1.0.1172. The
other 29 were the SSL error. On 1.0.1289 it was 27 of 30.

## The other limits are higher than the issues say

Three more issues from 12 November, written about version 1.0.322, list limits that would get in the way of a real test. Most of them have
moved since:

| What | In the issue | What I got to |
| --- | --- | --- |
| Objects in a bucket ([#30](https://github.com/aws/aws-emulator/issues/30)) | 1,000 | 15,000, no refusal |
| S3 data in one bucket ([#73](https://github.com/aws/aws-emulator/issues/73)) | 64 MiB | 825 MiB |
| S3 data in total (#73) | 128 MiB | 1,020 MiB, refused at 1,035 |
| Messages in an SQS queue ([#74](https://github.com/aws/aws-emulator/issues/74)) | 1,000 | 10,000, then refused |
| Message data in one queue (#74) | 8 MiB | **still 8 MiB** |

So you can test paging now. With 1,001 objects in a bucket, `list-objects-v2` gave me 1,000 and then 1, the way S3 does it.

Two things to plan for. About 1 GiB of S3 data is the end of the road for one emulator, and the error there is `ServiceUnavailable`, which doesn't mention
size either. It also used about 1.7 GiB of memory by then. And big SQS messages fill a queue fast: at about 256 KB each, 32 fit and number 33 is refused. All
queues together stop at 32 MiB.

## Why does AWS Emulator say "SSL validation failed"?

If small calls work and one big upload doesn't, it's the size. Use `aws s3 cp`, or keep a single `PutObject` under 16 MiB.

If every call fails, it really is the certificate. That happens when the emulator
[runs as its own Docker Compose service](/abhimanyu/articles/aws-emulator-docker-compose-service-name-tls/), for example.

## Try it

```bash
git clone https://github.com/Abhimanyu9988/showmerit
cd showmerit/labs/aws-emulator-s3-limits-retested
bash check.sh
```

You need Docker, about 8 minutes and 1 GiB of disk. No AWS account. I ran it twice on
[1.0.1172](https://github.com/Abhimanyu9988/showmerit/actions/runs/48550867963) and twice on
[1.0.1289](https://github.com/Abhimanyu9988/showmerit/actions/runs/49954761839), with AWS CLI 2.38.0, and the limits were in the same place all four times. The
AWS side of the comparison comes from the issues, I didn't upload anything to Amazon S3. Every result is in
[`evidence/`](https://github.com/Abhimanyu9988/showmerit/tree/main/labs/aws-emulator-s3-limits-retested/evidence).
