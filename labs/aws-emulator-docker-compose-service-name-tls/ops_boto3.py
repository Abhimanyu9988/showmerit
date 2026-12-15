"""The same S3 and SQS calls as ops.sh, with boto3. Prints one TSV line per call: case, tool, call, exit, detail.
Usage: python3 ops_boto3.py <case> <endpoint> <verify: ca|off>. Reads the client settings ops.sh exported."""
import os
import sys
import urllib.request
import ssl
import warnings

import boto3
from botocore.config import Config

warnings.filterwarnings("ignore")
case, ep, verify = sys.argv[1], sys.argv[2], sys.argv[3]
v = os.environ.get("AWS_CA_BUNDLE") if verify == "ca" else False
cfg = Config(retries={"max_attempts": 1}, connect_timeout=5, read_timeout=10, s3={"addressing_style": "path"})


def row(call, rc, detail):
    print(f"{case}\tboto3\t{call}\t{rc}\t{' '.join(str(detail).split())[:260]}", flush=True)


def err(e):
    return f"{type(e).__name__}: {e}"


s3 = boto3.client("s3", endpoint_url=ep, verify=v, config=cfg)
sqs = boto3.client("sqs", endpoint_url=ep, verify=v, config=cfg)
b, body = f"b-{case.lower()}-boto3", f"hello from case {case}".encode()
for call, fn in [
    ("s3.create-bucket", lambda: s3.create_bucket(Bucket=b)["ResponseMetadata"]["HTTPStatusCode"]),
    ("s3.put-object", lambda: s3.put_object(Bucket=b, Key="hello.txt", Body=body)["ETag"]),
    ("s3.get-object", lambda: "bytes match" if s3.get_object(Bucket=b, Key="hello.txt")["Body"].read() == body else 1 / 0),
]:
    try:
        row(call, 0, fn())
    except Exception as e:  # record the error the reader would see
        row(call, 1, err(e))
try:
    url = s3.generate_presigned_url("get_object", Params={"Bucket": b, "Key": "hello.txt"}, ExpiresIn=300)
    ctx = ssl.create_default_context(cafile=v) if v else ssl._create_unverified_context()
    got = urllib.request.urlopen(url, context=ctx if url.startswith("https") else None, timeout=10).read()
    row("s3.presigned-get", 0 if got == body else 99, "presigned GET bytes match" if got == body else f"returned {got[:80]!r}")
except Exception as e:
    row("s3.presigned-get", 1, err(e))
q = None
try:
    q = sqs.create_queue(QueueName=f"q-{case.lower()}-boto3")["QueueUrl"]
    row("sqs.create-queue", 0, q)
except Exception as e:
    row("sqs.create-queue", 1, err(e))
try:
    row("sqs.send-message", 0, sqs.send_message(QueueUrl=q or "missing", MessageBody=f"msg-{case}")["MessageId"])
except Exception as e:
    row("sqs.send-message", 1, err(e))
try:
    m = sqs.receive_message(QueueUrl=q or "missing", WaitTimeSeconds=2).get("Messages", [])
    ok = bool(m) and m[0]["Body"] == f"msg-{case}"
    row("sqs.receive-message", 0 if ok else 99, "body matches" if ok else f"messages: {m[:1]}")
except Exception as e:
    row("sqs.receive-message", 1, err(e))
