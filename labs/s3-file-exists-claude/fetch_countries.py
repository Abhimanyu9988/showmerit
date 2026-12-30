# The script that fails: it reads one small public file from NOAA's open-data bucket on S3 (no AWS account needed).
from urllib.parse import urlparse
import boto3
from botocore import UNSIGNED
from botocore.config import Config

SRC = "s3://noaa-ghcn-pds/ghcnd-countries.txt"
u = urlparse(SRC)
bucket, key = u.netloc, u.path
s3 = boto3.client("s3", region_name="us-east-1", config=Config(signature_version=UNSIGNED))
body = s3.get_object(Bucket=bucket, Key=key)["Body"].read().decode()
print(body.splitlines()[0])
