import boto3, sys
from botocore.config import Config
s = boto3.client("s3", endpoint_url=sys.argv[1], config=Config(s3={"addressing_style": "path"}))
op = sys.argv[2]
x = {"StorageClass": sys.argv[3]} if len(sys.argv) > 3 else {}
if op == "small": s.upload_file("small.bin", "lab", "small.bin", ExtraArgs=x)
elif op == "big": s.upload_file("big.bin", "lab", "big.bin", ExtraArgs=x)
elif op == "put": s.put_object(Bucket="lab", Key="p", Body=b"hello", **x)
elif op == "copy": s.copy({"Bucket": "lab", "Key": "src/small"}, "lab", "copied", ExtraArgs=x)
