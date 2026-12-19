"""One download through a presigned S3 URL. usage: client.py <library> <case>. Knows nothing about OpenTelemetry."""
import asyncio, sys
import boto3
from botocore.config import Config

lib, case = sys.argv[1:]
endpoint = {"refused": "http://target:9", "dns": "http://no-such-host.invalid"}.get(case, "http://target:8080")
# AWS's documented example key and a made-up token: no real secret anywhere.
s3 = boto3.client("s3", endpoint_url=endpoint, region_name="eu-central-1",
                  aws_access_key_id="AKIAIOSFODNN7EXAMPLE", aws_secret_access_key="wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY",
                  aws_session_token="IQoJb3JpZ2luX2VjEXAMPLELABTOKEN",
                  config=Config(signature_version="s3v4", s3={"addressing_style": "path"}))
url = s3.generate_presigned_url("get_object", Params={"Bucket": "receipts", "Key": f"{case}/101.json"}, ExpiresIn=300)
if lib == "url":  # only print it, for the server test
    print(url.split("?", 1)[1]); sys.exit()


def go():
    if lib == "requests":
        import requests
        return requests.get(url, timeout=2).status_code
    if lib == "httpx":
        import httpx
        return httpx.get(url, timeout=2).status_code
    if lib == "urllib":
        import urllib.request
        return urllib.request.urlopen(url, timeout=2).status
    if lib == "urllib3":
        import urllib3
        return urllib3.PoolManager().request("GET", url, timeout=2, retries=False).status
    if lib == "urllib3-retries":  # urllib3's own default, 3 retries, as most code has it
        import urllib3
        return urllib3.PoolManager().request("GET", url, timeout=2).status
    if lib == "aiohttp":
        import aiohttp

        async def f():
            async with aiohttp.ClientSession(timeout=aiohttp.ClientTimeout(total=2)) as s:
                async with s.get(url) as r:
                    return r.status
        return asyncio.run(f())
    raise SystemExit("unknown library")


try:
    print("RESULT", lib, case, go())
except Exception as e:
    print("RESULT", lib, case, type(e).__name__)
