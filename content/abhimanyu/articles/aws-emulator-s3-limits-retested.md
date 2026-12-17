---
title: 'AWS Emulator 1.0.1172 Limits Retested: 25,001 S3 Objects, 16 MiB PutObject'
description: Four AWS Emulator issues, open on 10 Dec 2026, say S3 and SQS refuse writes at sizes Amazon S3 and SQS accept. I reran each
  report's own commands on AWS Emulator 1.0.1172, then went past them, and again on 1.0.1289 on 17 Dec, each time on two
  GitHub runners. Same limits.
  The 1,000-object and 64 MiB-per-bucket S3 caps did not stop anything (25,001 objects; 1,020 MiB in total).
  With the CLI's default checksum setting a single PutObject of 16 MiB still fails, mostly as a misleading SSL error,
  and anything over 16 MiB failed with either setting. SQS took 10,000 messages per queue, but only 8 MiB per queue and
  32 MiB in total.
date: '2026-12-21'
linkedin_date: '2026-12-21'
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
linkedin: |-
  AWS Emulator holds 25,001 S3 objects. A 20 MiB PUT fails.

  I reran four GitHub issues on version 1.0.1172, then again on 1.0.1289 on 17 Dec. Same limits.

  The issues, filed against 1.0.322, say the emulator refuses S3 and SQS writes that AWS accepts. I ran each issue's own commands, then went past them. Two GitHub runners per version.

  What no longer stopped anything
  ↳ 1,000 objects per bucket: 25,001 objects in three buckets, list pages of 1,000 + 1, one delete-objects of 1,000 keys.
  ↳ 64 MiB per bucket, 128 MiB in total: 1,020 MiB stored. The next 15 MiB object (1,035 MiB) got ServiceUnavailable.
  ↳ SQS 1,000 messages per queue: now 10,000. The batch past 10,000 got OverLimit.

  What still does
  ↳ One PutObject of 16 MiB at the CLI's default settings; over 16 MiB with any setting. Most came back as "SSL validation failed ... unknown error", not 413.
  ↳ With the default checksum framing, the largest body stored was 16,777,013 bytes. With AWS_REQUEST_CHECKSUM_CALCULATION=when_required, exactly 16 MiB.
  ↳ SQS: 8 MiB per queue (32 messages of 256,001 bytes) and 32 MiB across queues.

  The fix for big files: multipart. aws s3 cp stored 64 MiB and read it back intact.

  Do your emulator tests upload anything over 16 MiB in one request?

  Lab, results and logs: https://showmerit.com/abhimanyu/articles/aws-emulator-s3-limits-retested/

  #AWS #S3 #Testing #showmerit
---
[AWS Emulator](https://github.com/aws/aws-emulator) runs S3 and SQS on your own machine; this lab needed no AWS
account. Four of its open issues, all filed on 12 Nov 2026 against version 1.0.322, report the same kind of
problem: S3 or SQS refuses a write at a size or count that Amazon S3 and SQS accept. Together they have 33 reactions and
12 comments, and all four were still open on 10 Dec.

The emulator has shipped many releases since. On 10 Dec I wanted to know which of those limits still stopped a test,
and exactly where. So I ran each issue's own sizes and commands on 1.0.1172, released 9 Dec 2026, then went past them.

*Rerun on 17 Dec 2026 on 1.0.1289, released 16 Dec: every limit below was in the same place, on both runners. Numbers
are from the 10 Dec runs unless they say otherwise.*

**On AWS Emulator 1.0.1172 and 1.0.1289, the 1,000-object, 64 MiB-per-bucket, 128 MiB-total and 1,000-message caps no longer
stopped anything.** One bucket took 1,001 objects and three buckets 25,001, one bucket held 825 MiB, and an SQS queue
took 10,000 messages. The emulator still has limits, just higher ones: S3 refused the write that would have taken it
from 1,020 to 1,035 MiB in total, and SQS refused the batch that would have taken a queue past 10,000 messages.
**With the CLI's default settings, a single PutObject of 16 MiB still fails**, and anything over 16 MiB failed with
either checksum setting. It usually fails as an SSL error rather than the HTTP 413 in the issue.

**TL;DR**
- **S3 objects per bucket ([#30](https://github.com/aws/aws-emulator/issues/30)):** 25,001 objects stored in three
  buckets (1,001, 9,000 and 15,000), 0 failed uploads. `list-objects-v2` returned 1,000 keys with `IsTruncated=True`,
  then 1. One `delete-objects` request with 1,000 keys deleted 1,000.
- **S3 bytes per bucket and in total ([#73](https://github.com/aws/aws-emulator/issues/73)):** the issue's script
  passed (75 MiB in one bucket, 195 MiB in three). Then 55 more 15 MiB objects went into one bucket (825 MiB in it,
  1,020 MiB in all); the 56th, which would have made 1,035 MiB, got `ServiceUnavailable`.
- **One PutObject of 16 MiB ([#67](https://github.com/aws/aws-emulator/issues/67)):** still refused at the CLI's
  default settings, and over 16 MiB at any setting. Of the 30 refused tries in the size list and the
  checksum comparison (15 per runner; the `--debug` call and binary-search probes not counted), 29 came back as
  `SSL validation failed ... [SYS] unknown error`, 1 as `413 Request Entity Too Large`.
  With the CLI's default checksum framing the largest body stored was 16,777,013 bytes; with
  `AWS_REQUEST_CHECKSUM_CALCULATION=when_required`, exactly 16,777,216 (16 MiB). `aws s3 cp` stored 64 MiB as multipart.
- **SQS ([#74](https://github.com/aws/aws-emulator/issues/74)):** batch 101 of 10, refused in the issue, was accepted.
  A queue took 10,000 messages and refused the next batch with `OverLimit` ("at most 10000 messages per queue"). The
  8 MiB per queue from the issue did not change: the 33rd message of 256,001 bytes was refused in each of four queues.
  A fifth queue took 3 before "at most 33554432 message bytes in total" (32 MiB, the total the issue found in the
  source).
- **Setup:** AWS Emulator **1.0.1172** and **1.0.1289**, AWS CLI **2.38.0** at default settings, Amazon Linux 2023
  container, two GitHub runners per version, the same limits on all four.

## What to plan for

- **Files of 16 MiB or more: upload them as multipart.** `aws s3 cp`, which splits large files into parts, stored a
  64 MiB file that read back with the same sha256. The issue's own workaround is to force multipart with parts under
  16 MiB; this lab verified only `aws s3 cp` with a 64 MiB file, not SDK transfer managers or part sizes. Code that sends one `PutObject` of 16 MiB at default CLI settings, or over 16 MiB at any setting,
  fails on the emulator.
- **Expect an "SSL validation failed ... unknown error" rather than a 413.** 29 of the 30 refused
  PutObject tries above the edge surfaced that way (27 of 30 on 1.0.1289), while smaller calls to the same endpoint succeeded. If you see it
  on a large single upload to the emulator, check the body size before the certificate.
- **The edge depends on the CLI's checksum setting.** For the captured 16,773,120-byte PutObject, the default setting
  used `aws-chunked` framing with a `CRC64NVME` checksum, and the largest file that got through at that setting was
  16,777,013 bytes. With `AWS_REQUEST_CHECKSUM_CALCULATION=when_required` the captured call used a plain body with
  `Content-Length`, and exactly 16,777,216 bytes got through. Both fit one 16 MiB cap on the request body, with 203 bytes of framing in the default
  case. That is my reading of the two edges; a 26 Nov comment on
  [#67](https://github.com/aws/aws-emulator/issues/67) gives the same cause for 1.0.624.
- **Budget about 1 GiB of S3 data per emulator process.** `ServiceUnavailable` ("Service is unable to handle request")
  at the 1,020 to 1,035 MiB edge matched the emulator's retained-bytes limit in this lab; if you hit it there, keep
  less test data in the emulator or restart it (this run did not test deleting objects as a way back). Memory use (RSS) went from 383 MiB at
  start to about 1.7 GiB after this case, so give the container room.
- **SQS backlogs: count is fine to 10,000 per queue, bytes are the tighter limit.** With messages of about 256 KB,
  8 MiB per queue is 32 messages, and 32 MiB across all queues was 131 messages in this run. Keep test bodies small, or
  drain queues between tests.

## Why it matters

[aws/aws-emulator](https://github.com/aws/aws-emulator) had 10,836 stars and 599 forks on 10 Dec 2026. The four issues,
read the same day:

- [#67](https://github.com/aws/aws-emulator/issues/67) "S3: PutObject with a body of 16 MiB or more is refused with HTTP
  413 Content Too Large": 12 reactions, 4 comments.
- [#30](https://github.com/aws/aws-emulator/issues/30) "per-bucket limit of 1,000 objects prevents testing code that
  relies on S3's 1,000-item page and batch sizes": 9 reactions, 4 comments.
- [#73](https://github.com/aws/aws-emulator/issues/73) "S3: PutObject is refused once a bucket holds 64 MiB, or all
  buckets hold 128 MiB, of objects": 8 reactions, 2 comments.
- [#74](https://github.com/aws/aws-emulator/issues/74) "SQS: SendMessage is refused with OverLimit after 1,000 messages
  or 8 MiB in a queue": 4 reactions, 2 comments.

They matter to anyone testing upload, batch, pagination or backlog code against the emulator. S3 list pages and
`delete-objects` batches are 1,000 items, so a test of paging needs more than 1,000 objects; build artifacts and
document snapshots are often tens of MiB. A related request, [#399](https://github.com/aws/aws-emulator/issues/399)
(8 reactions), asks for these limits to be documented and configurable. `aws-emulator --help` lists no size
or count option in either version, so this lab measures where the limits are by hitting them.

## A few words first

- **PutObject.** The S3 call that uploads a whole object in one request. Amazon S3 accepts up to 5 GB that way.
- **Multipart upload.** Large files go up as several parts in separate requests, then S3 joins them. `aws s3 cp` does
  this for large files on its own.
- **Checksum framing.** In the captured PutObject, AWS CLI 2.38.0 at default settings sent a `CRC64NVME` checksum in
  `aws-chunked` encoding, which wraps the body in a few bytes of framing. With
  `AWS_REQUEST_CHECKSUM_CALCULATION=when_required` it sent the plain body with a `Content-Length` header instead.
- **Backlog.** Messages waiting in an SQS queue that nobody has received yet.

## How the lab works

[`check.sh`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/aws-emulator-s3-limits-retested/check.sh)
starts an Amazon Linux 2023 container, installs AWS CLI v2 and the AWS Emulator RPM from its latest-release link, starts the emulator with default options and points the CLI at it with the settings the emulator writes to
its home folder. Then
[`run.sh`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/aws-emulator-s3-limits-retested/run.sh) runs the
four cases. Each case starts with the buckets or queues of the case before removed.

```text
#67  put-object 16,773,120 B and 16 MiB - 1, then 16, 20, 64 and 100 MiB three times each; stored ones read back (sha256)
     --debug of one refused 20 MiB call; request headers and a binary search for the largest body stored,
     with the default checksum setting and with AWS_REQUEST_CHECKSUM_CALCULATION=when_required
     aws s3 cp of 64 MiB (multipart) as contrast
#73  the issue's script: five 15 MiB objects in one bucket, four in each of two more,
     then up to 60 more in a fourth bucket, stopping at the first refusal; every object read back (sha256)
#30  aws s3 cp --recursive: 1,001 objects in one bucket, 9,000 and 15,000 in two more;
     list-objects-v2 page 1 and page 2; one delete-objects request with 1,000 keys
#74  the issue's script: batches of 10 one-byte messages (300 one at a time, then to 1,001 batches, 8 at a time);
     40 messages of 256,001 bytes into each of five queues, moving on after a refusal
```

Every call's exit code and first error line, or what was read back, goes into `results.tsv`. GitHub Actions ran it twice
on two separate runners for each version: 1.0.1172
([run 48550867963](https://github.com/Abhimanyu9988/showmerit/actions/runs/48550867963)) and 1.0.1289
([run 49954761839](https://github.com/Abhimanyu9988/showmerit/actions/runs/49954761839)).

## What the runs showed

All four runs gave the same limits. Only the form of some PutObject refusals differed (below).

**#30, objects per bucket.** `aws s3 cp --recursive` stored 1,001 of 1,001, 9,000 of 9,000 and 15,000 of 15,000
objects, with no failed uploads. The first `list-objects-v2` page of the 1,001-object bucket returned
`KeyCount=1000 IsTruncated=True` with a continuation token, and the second `KeyCount=1 IsTruncated=False`, which is how
S3 pages. A single `delete-objects` call with 1,000 keys returned `Deleted=1000 Errors=0` and left 1 object.

**#73, bytes.** The issue's script stored all 13 objects: `demo-one` held 5 objects (78,643,200 bytes), past the
64 MiB the issue hit, and the three buckets held 195 MiB, past 128 MiB. Every object read back with the same sha256. In
the fourth bucket, objects 1 to 55 were stored (865,075,200 bytes in the bucket, 1,020 MiB across all four). Object 56
got:

```text
An error occurred (ServiceUnavailable) when calling the PutObject operation (reached max retries: 2): Service is unable to handle request.
```

The emulator's source on its main branch, read the same day, sets `MAX_RETAINED_BYTES_TOTAL`, the bytes of object
payload kept "across every bucket", to 1 GiB, and its stored-versions limit, described as the same kind of bound, is
"refused with the code S3 answers a request it cannot handle with"
([state.rs](https://raw.githubusercontent.com/aws/aws-emulator/main/services/service-com-amazonaws-s3-amazons3/src/state.rs);
lines saved in `evidence/sources-emulator-source.log`). Main may be ahead of 1.0.1172, so this only corroborates; the
measured edge, between 1,020 and 1,035 MiB, is consistent with it.

**#67, one PutObject.** 16,773,120 bytes, the size the issue stored, was stored and read back. Every larger size
in the issue-67 list was refused at default settings on both runners: 16 MiB - 1 byte, then 16, 20, 64 and 100 MiB three
times each (13 calls), and 16 MiB - 1 and 16 MiB once more in the checksum comparison below (2 calls). The error came in two forms:

```text
aws: [ERROR]: SSL validation failed for https://127.0.0.1:9297/<bucket>/20m [SYS] unknown error (_ssl.c:2509)
aws: [ERROR]: An error occurred (413) when calling the PutObject operation: Request Entity Too Large
```

Of those 30 refused tries, 15 per runner (the `--debug` call and the binary-search probes are not counted), 29 were the first form and 1 the second (16 MiB - 1 on runner 1). In
`--debug`, a refused 20 MiB call logged "Exception received when sending HTTP request" three times, one per attempt,
then ended with `botocore.exceptions.SSLError`.

The request headers explained the odd edge. With the default checksum setting, the CLI sent the 16,773,120-byte file
with `Content-Encoding: aws-chunked`, `Transfer-Encoding: chunked` and `x-amz-sdk-checksum-algorithm: CRC64NVME`; with
`when_required` it sent `Content-Length: 16773120` and nothing else of that kind. A binary search (13 steps in each
mode, with `AWS_MAX_ATTEMPTS=1` in `run.sh` so a refusal was not retried) found:

| CLI checksum setting | Largest body stored | Smallest refused |
| --- | --- | --- |
| default (`when_supported`) | 16,777,013 bytes | 16,777,014 bytes |
| `AWS_REQUEST_CHECKSUM_CALCULATION=when_required` | 16,777,216 bytes (16 MiB) | 16,777,217 bytes |

With `when_required`, 16 MiB - 1 and exactly 16 MiB were stored and read back with matching sha256. `aws s3 cp` of the
64 MiB file, which goes up as multipart, was stored and read back intact.

**#74, SQS.** The issue's 101 batches of 10 were accepted. Batches went on being accepted up to 10,000 messages
(`ApproximateNumberOfMessages=10000`); one batch was refused with:

```text
An error occurred (OverLimit) when calling the SendMessageBatch operation: This emulator holds at most 10000 messages per queue; queue backlog-... cannot take 10 more. Delete messages from it first.
```

The 8 MiB per queue was the limit in the issue. Each of four queues took 32 messages of 256,001 bytes and refused the 33rd:
"This emulator holds at most 8388608 message bytes per queue". The fifth queue took 3, then: "This emulator holds at
most 33554432 message bytes in total; it cannot take 256001 more." That was 131 messages, 32.0 MiB, across five queues.
The emulator's SQS source on main has the same three numbers: 10,000 messages and 8 MiB per queue, 32 MiB in total.

The emulator answered its health check at the end of all four runs.

## Try it yourself

```bash
git clone https://github.com/Abhimanyu9988/showmerit
cd showmerit/labs/aws-emulator-s3-limits-retested
bash check.sh
```

Needs Docker. Results land in `evidence/local/`: `results.tsv` (one line per call), `run.log`, `headers-16773120.txt`,
`debug-20m.txt` and `emulator-help.txt`.

To see the PutObject edge yourself (results from 1.0.1172 and 1.0.1289), with the emulator's client settings already exported:

```bash
head -c 16777216 /dev/urandom > 16m.bin
aws s3api create-bucket --bucket edge-test
aws s3api put-object --bucket edge-test --key a --body 16m.bin            # refused
AWS_REQUEST_CHECKSUM_CALCULATION=when_required \
  aws s3api put-object --bucket edge-test --key b --body 16m.bin          # stored
head -c 67108864 /dev/urandom > 64m.bin
aws s3 cp 64m.bin s3://edge-test/c                                        # multipart: stored
```

## What this lab didn't test

- Amazon S3 and SQS themselves. The AWS side is what the AWS docs quoted in each issue say.
- SDKs other than AWS CLI v2 (which uses botocore), and SDK transfer managers.
- `UploadPart` and `CopyObject` sizes, versioned buckets, and the 250,000 stored-versions limit in the S3 source.
- The count of SQS messages across all queues, FIFO queues, and message bodies above 256,001 bytes.
- Other emulator versions, macOS and ARM64.

## Every file in this lab

- [`README.md`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/aws-emulator-s3-limits-retested/README.md)
- [`check.sh`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/aws-emulator-s3-limits-retested/check.sh)
- [`run.sh`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/aws-emulator-s3-limits-retested/run.sh)
- [`evidence/`](https://github.com/Abhimanyu9988/showmerit/tree/main/labs/aws-emulator-s3-limits-retested/evidence):
  logs, results tables, request headers and the quoted source lines; the 1.0.1289 runs are in `v1.0.1289/`

## Sources

- [aws/aws-emulator issue 67: PutObject of 16 MiB or more refused with HTTP 413](https://github.com/aws/aws-emulator/issues/67)
- [aws/aws-emulator issue 30: per-bucket limit of 1,000 objects](https://github.com/aws/aws-emulator/issues/30)
- [aws/aws-emulator issue 73: PutObject refused past 64 MiB per bucket or 128 MiB in total](https://github.com/aws/aws-emulator/issues/73)
- [aws/aws-emulator issue 74: SQS OverLimit after 1,000 messages or 8 MiB](https://github.com/aws/aws-emulator/issues/74)
- [aws/aws-emulator issue 399: document the emulator's capacity limits](https://github.com/aws/aws-emulator/issues/399)
- [AWS Emulator S3 state.rs on main](https://raw.githubusercontent.com/aws/aws-emulator/main/services/service-com-amazonaws-s3-amazons3/src/state.rs) and [SQS state.rs on main](https://raw.githubusercontent.com/aws/aws-emulator/main/services/service-com-amazonaws-sqs-amazonsqs/src/state.rs)
- [Amazon S3: uploading objects](https://docs.aws.amazon.com/AmazonS3/latest/userguide/upload-objects.html)
- [Amazon S3: ListObjectsV2](https://docs.aws.amazon.com/AmazonS3/latest/API/API_ListObjectsV2.html)
