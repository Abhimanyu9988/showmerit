---
title: 'AWS Emulator Persistence: What S3, SQS and DynamoDB Keep After a Restart'
description: 'AWS Emulator keeps no S3, SQS or DynamoDB data after a restart, even with a Docker volume. I timed three ways to get it back: 3.7 to 9.3 seconds.'
date: '2026-12-22'
linkedin_date: '2026-12-22'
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
linkedin: |-
  I gave AWS Emulator a Docker volume, then restarted it.
  Bucket, queue and table: all gone.

  The volume only holds its certificate, its keys and its config. The data lives in memory, and AWS's guide says so.

  I tried docker stop, docker kill, docker restart and the emulator's own idle timeout. Same result each time. And every start makes new keys, so a client that still has the old ones gets InvalidAccessKeyId.

  What worked, with 101 objects, 15 messages and 50 items:

  ↳ docker pause instead of stop. Everything was still there 60 seconds later, keys included.
  ↳ Running the seed script again: 7 to 9 seconds.
  ↳ Copying S3 and DynamoDB to files and back: about 4 seconds to put back. It doesn't cover the queue.
  ↳ emupersist, a small open-source proxy that records your writes and replays them: back in about 4 seconds, queue included, even after docker kill. It's new and it isn't from AWS, so test data only.

  My pick is the seed script. A colleague can read it in a pull request.

  Scripts and logs: https://showmerit.com/abhimanyu/articles/aws-emulator-restart-persistence/

  How do you fill your local AWS before a test?

  #AWS #Docker #Testing #showmerit
---

I had a bucket, a queue and a table in [AWS Emulator](https://github.com/aws/aws-emulator), and its folder on a Docker
volume. Then I restarted the container:

```text
aws: [ERROR]: An error occurred (NoSuchBucket) when calling the ListObjectsV2 operation: The specified bucket does not exist
aws: [ERROR]: An error occurred (AWS.SimpleQueueService.NonExistentQueue) when calling the GetQueueUrl operation: The specified queue does not exist.
aws: [ERROR]: An error occurred (ResourceNotFoundException) when calling the Scan operation: Requested resource not found
```

The volume worked fine. There was just no data on it to keep. The emulator holds your resources in memory, and
[AWS's user guide](https://docs.aws.amazon.com/pdfs/emulator/latest/userguide/emulator-ug.pdf) says it "deletes all
resources when it stops".

People want that changed: [issue #20](https://github.com/aws/aws-emulator/issues/20), "Add persistence to maintain data
across restarts", had 38 reactions on 17 December and was still open. Until it is, I wanted to know what you lose, what else breaks, and
what the quickest way back is.

**TL;DR**
- **Nothing survives** `docker stop`, `docker kill`, `docker restart` or `--idle-timeout`, with or without a clean exit.
- **The keys and the certificate change too.** A client that still holds the old ones gets `InvalidAccessKeyId` or a
  certificate error, which looks nothing like "your data is gone".
- **Only need a break?** `docker pause` kept everything, keys included.
- **Need it back after a restart?** Run a seed script (7.0 and 9.3 s here), copy S3 and DynamoDB through files (3.7 and 4.5 s to put back,
  no queue), or put [emupersist](#way-3-record-the-writes-and-replay-them) in front (3.9 and 4.2 s, queue included).
- AWS Emulator **1.0.1295**, released 17 December 2026. Two GitHub runners, the same result in every case
  ([run 50006212523](https://github.com/Abhimanyu9988/showmerit/actions/runs/50006212523)).

## What each way of stopping leaves behind

The test data is small and easy to count: 101 S3 objects (one of them 10 MiB), a queue with 20 messages sent and 5 already
handled, and a table with 50 items, one of them updated later. After each restart I read all of it back.

| How it went down | Data after | Keys and certificate | Files left while it was down |
| --- | --- | --- | --- |
| `docker stop`, then start | gone | new | none |
| `docker kill`, then start | gone | new | **all four, from the old run** |
| `docker restart` | gone | new | not checked |
| `--idle-timeout 20`, then start | gone | new | none |
| `docker pause` for 60 s, then unpause | **all there** | **same** | not checked |

The four files are `ca.pem`, `config`, `emulator_credentials` and `truststore.p12`, in `~/.aws/emulator/9297`. After a
kill they're still there with nothing running behind them. So if your test script waits for `ca.pem` to appear, it can go
ahead too early. Wait for `https://127.0.0.1:9297/__admin/health` to answer instead.

## The error you see may not mention data at all

I kept a copy of the old keys and the old certificate, and used each one after the restart:

```text
old keys:         An error occurred (InvalidAccessKeyId) when calling the ListBuckets operation: The AWS Access Key Id you provided does not exist in our records.
old certificate:  SSL validation failed for https://127.0.0.1:9297/ [SSL: CERTIFICATE_VERIFY_FAILED] certificate verify failed: self-signed certificate (_ssl.c:1152)
```

If your app was working a minute ago and now says one of these, check whether the emulator restarted. Point your settings
at the files in `~/.aws/emulator/9297`, don't copy what's in them, and restart anything that read them earlier. If the
emulator runs in its own container, [the certificate has one more catch](/abhimanyu/articles/aws-emulator-docker-compose-service-name-tls/).

## Way 1: run a seed script again

This is the one I'd use. The same script that made the data the first time made it again after the restart, in 9.3
seconds on one runner and 7.0 on the other. The result was complete, queue included.

A colleague can also read in a pull request what your test data is. If your tests already use
Terraform, that can be your script for the resources;
[here's how S3 buckets behave with it on the emulator](/abhimanyu/articles/terraform-aws-s3-bucket-on-aws-emulator-6-22-vs-6-23/).

It doesn't help with data you made by hand while debugging. That's what the next two are for.

## Way 2: copy it to files, then back

Before you stop the emulator:

```bash
aws s3 sync s3://orders-files ./export/s3
aws dynamodb describe-table --table-name orders --output json > ./export/table.json
aws dynamodb scan --table-name orders --output json > ./export/items.json
```

After the start, create the bucket and the table again, sync the files back, and write the items in batches of 25.
[`import.sh`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/aws-emulator-restart-persistence/import.sh) does
that for a simple table with no indexes.

Copying out took 1.6 and 1.1 seconds, and copying back 4.5 and 3.7. All 101 objects and 50 items returned, with the updated item
still updated. The queue didn't: these scripts don't touch it. You also have to remember to do it *before* the
restart, so it's no use after a crash.

## Way 3: record the writes and replay them

[emupersist](https://github.com/beansandroasters/emupersist) is a small open-source proxy. It starts the emulator for you,
writes every request that changes something to a file, and sends them all again the next time it starts. I built it from a
fixed commit (you need Rust and a C compiler) and ran it like this, with `/journal` on a volume:

```bash
cargo install --locked --git https://github.com/beansandroasters/emupersist --rev 255ef4ec4d12d16de6f119be662bc18aa7949663
emupersist run --store file:/journal/journal.jsonl -- -t off
export AWS_ENDPOINT_URL=http://127.0.0.1:4566 AWS_ACCESS_KEY_ID=test AWS_SECRET_ACCESS_KEY=test AWS_REGION=us-east-1
```

It brought back everything: 101 objects with the 10 MiB one byte for byte, 15 messages (not 20, so the 5 handled ones
stayed handled), 50 items and the update. That held after `docker stop` and after `docker kill`. It took 4.2 and 3.9 seconds,
counting the emulator's own start. An object I added after a replay was there after the next restart too. And your
clients don't notice the restart in their settings, because the address and keys stay the same.

Know what you're getting before you use it:

- It's very young. It had 1 star when I looked, there's no release to download, and it isn't from AWS.
- It turns the emulator's signature check off, and your clients talk to it over plain HTTP.
- The file holds your requests as they were sent, so use test values only. It never shrinks: 118 requests took 14 MB here.
- Timers start again at each replay: its README says SQS retention and DynamoDB TTL count from the start, not from when
  you wrote the data.
- Its README says `emupersist run` can't start the emulator on macOS and Windows, because AWS's guide runs it in Docker
  there. This lab ran both in one Linux container.

## Which one to use

| You want to | Use |
| --- | --- |
| Step away for a while on a machine that stays on | `docker pause` |
| The same data for every test run | a seed script |
| Keep something you made by hand, once | files, before you stop it |
| Keep working on the same data for days, queue included | emupersist, with test data only |

Sometimes losing everything is what you want, too: AWS's guide points out that a restart gives your tests a clean state.

## Does AWS Emulator save data to disk?

No. It keeps resources in memory and deletes them when it stops. A volume on `~/.aws/emulator` saves none of your S3, SQS
or DynamoDB data. I checked on 1.0.1295.

## Why do I get InvalidAccessKeyId after restarting AWS Emulator?

It makes new keys at every start, and your client still has the old ones. Read
`~/.aws/emulator/9297/emulator_credentials` again, then check your data, because that's gone as well.

## Does docker pause keep AWS Emulator data?

It did here, for 60 seconds, with the same keys and certificate. The data is still only in memory, so don't count on it
through a reboot.

## Run the whole lab

```bash
git clone https://github.com/Abhimanyu9988/showmerit
cd showmerit/labs/aws-emulator-restart-persistence
bash check.sh
```

It took 6 and 7 minutes on GitHub runners, more than half of it building the image and waiting out the pause. No AWS account. I tested S3, SQS and DynamoDB with AWS
CLI v2 on x86-64; other services, SDKs, big data sets and a real reboot weren't part of it. Both runs' output is in
[`evidence/`](https://github.com/Abhimanyu9988/showmerit/tree/main/labs/aws-emulator-restart-persistence/evidence).
