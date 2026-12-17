---
title: 'Get Your AWS Emulator Data Back After a Restart'
description: 'AWS Emulator keeps S3, SQS and DynamoDB in memory, so a restart empties it, Docker volume or not. A seed script had my data back in under 10 seconds.'
date: '2026-12-22'
author: Abhimanyu Bajaj
tags:
- aws
- aws-emulator
- s3
- sqs
- testing
lab_url: https://github.com/Abhimanyu9988/showmerit/tree/main/labs/aws-emulator-restart-persistence
evidence_url: https://github.com/Abhimanyu9988/showmerit/tree/main/labs/aws-emulator-restart-persistence/evidence
laptop_text: Builds a container with AWS Emulator, AWS CLI v2 and the emupersist proxy, stops, kills, restarts, idles and
  pauses it, then times three ways to have the data again, and deletes everything. Free, no AWS account. Needs Docker;
  6 to 7 minutes on a GitHub runner.
---

I had a bucket, a queue and a table in [AWS Emulator](https://github.com/aws/aws-emulator), and its folder on a Docker volume. I restarted the
container and asked for them again:

```text
aws: [ERROR]: An error occurred (NoSuchBucket) when calling the ListObjectsV2 operation: The specified bucket does not exist
aws: [ERROR]: An error occurred (AWS.SimpleQueueService.NonExistentQueue) when calling the GetQueueUrl operation: The specified queue does not exist.
aws: [ERROR]: An error occurred (ResourceNotFoundException) when calling the Scan operation: Requested resource not found
```

The volume was fine. There was just nothing on it to keep. The emulator holds your buckets, queues and tables in memory, and
[AWS's guide](https://docs.aws.amazon.com/pdfs/emulator/latest/userguide/emulator-ug.pdf) says it "deletes all resources when it stops".

People would like that to change. [The request for it](https://github.com/aws/aws-emulator/issues/20) had 38 reactions on 17 December and was still open.

**Until then, the answer I'd go with is boring: keep a script that makes your test data, and run it again.** Mine took 9.3 seconds on one machine and 7.0
on the other, and everything was back, the queue too.

## Only stepping away for a bit? Pause it

```bash
docker pause <container>
docker unpause <container>
```

That kept everything, for the 60 seconds I tried it. The data is still only in memory, so it won't help you through a reboot. Every other way I
stopped it lost the lot:

| How it went down | Data after | Keys and certificate |
| --- | --- | --- |
| `docker stop`, then start | gone | new |
| `docker kill`, then start | gone | new |
| `docker restart` | gone | new |
| `--idle-timeout 20`, then start | gone | new |
| `docker pause`, then unpause | **all there** | **same** |

## The error may not say a word about data

Look at the last column. The emulator makes new keys and a new certificate at every start. If your app still has the old ones, this is what you
see:

```text
old keys:         An error occurred (InvalidAccessKeyId) when calling the ListBuckets operation: The AWS Access Key Id you provided does not exist in our records.
old certificate:  SSL validation failed for https://127.0.0.1:9297/ [SSL: CERTIFICATE_VERIFY_FAILED] certificate verify failed: self-signed certificate (_ssl.c:1152)
```

That looks like a login problem. If it worked a minute ago, check whether the emulator restarted. Point your settings at the files in
`~/.aws/emulator/9297` instead of copying what's in them, and restart whatever read them earlier.

One more trap: after a `docker kill`, the old files are still lying there with nothing running behind them. A test script that waits for
`ca.pem` to appear will start too early. Wait for `https://127.0.0.1:9297/__admin/health` to answer.

## What if I made the data by hand?

Then a script doesn't help, and you have two choices.

**Copy it out before you stop.** S3 and DynamoDB go to plain files:

```bash
aws s3 sync s3://orders-files ./export/s3
aws dynamodb describe-table --table-name orders --output json > ./export/table.json
aws dynamodb scan --table-name orders --output json > ./export/items.json
```

[`import.sh`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/aws-emulator-restart-persistence/import.sh) puts a simple table and the
bucket back. That took 4.5 and 3.7 seconds. The queue doesn't come along, and you have to think of it before the crash.

**Or record everything.** [emupersist](https://github.com/beansandroasters/emupersist) is a small open-source proxy that sits in front of the emulator. It writes down
every request that changes something and plays them all back at the next start. It brought back everything, even after a `docker kill`, in 4.2
and 3.9 seconds. The queue had 15 messages again, not 20, because I'd already handled 5. Your app keeps the same address and keys, so it doesn't notice.

It's very young, though. It had 1 star when I looked, there's no release to download, and it isn't from AWS. It also turns the emulator's signature
check off, your app talks to it over plain HTTP, and its file keeps your requests as they were sent. Test values only. The
[lab's Dockerfile](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/aws-emulator-restart-persistence/Dockerfile) shows the exact version I built.

## Does AWS Emulator save data to disk?

No. I checked on 1.0.1295, released on 17 December 2026. A volume on `~/.aws/emulator` saves none of your S3, SQS or DynamoDB data.

Sometimes that's what you want. Every start is a clean start, and AWS's guide says so too.

## Try it

```bash
git clone https://github.com/Abhimanyu9988/showmerit
cd showmerit/labs/aws-emulator-restart-persistence
bash check.sh
```

You need Docker and about 7 minutes, no AWS account. I used 101 S3 objects, one queue, a table with 50 items and AWS CLI v2, and
[both runs](https://github.com/Abhimanyu9988/showmerit/actions/runs/50006212523) ended the same way in every case. Other services, SDKs and a real
reboot weren't part of it. Running the emulator in its own container?
[The certificate has one more catch](/abhimanyu/articles/aws-emulator-docker-compose-service-name-tls/).
