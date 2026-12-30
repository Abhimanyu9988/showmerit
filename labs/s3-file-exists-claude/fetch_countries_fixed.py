# The same script with the fix both Claude chats gave: Key=key.lstrip("/").
from urllib.parse import urlparse
import boto3
from botocore import UNSIGNED
from botocore.config import Config

SRC = "s3://noaa-ghcn-pds/ghcnd-countries.txt"
u = urlparse(SRC)
bucket, key = u.netloc, u.path
s3 = boto3.client("s3", region_name="us-east-1", config=Config(signature_version=UNSIGNED))
body = s3.get_object(Bucket=bucket, Key=key.lstrip("/"))["Body"].read().decode()
print(body.splitlines()[0])
