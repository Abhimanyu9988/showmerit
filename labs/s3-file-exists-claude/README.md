# Error. Prompt. Proof. #5: The File Exists. S3 Says It Doesn't. (30 Dec 2026)

`aws s3 ls` shows the file. Our Python script asks S3 for it with boto3 and gets
`botocore.errorfactory.NoSuchKey: An error occurred (NoSuchKey) when calling the GetObject operation: The specified key does not exist.`

**Where:** real Amazon S3, NOAA's public open-data bucket `noaa-ghcn-pds` (the small file `ghcnd-countries.txt`, 3,659 bytes), read without an AWS account (`--no-sign-request`, botocore `UNSIGNED`). $0. Not our own bucket, no credentials, no IAM.

**The cause we built in on purpose:** the script takes the key from `urlparse("s3://noaa-ghcn-pds/ghcnd-countries.txt").path`, which is `/ghcnd-countries.txt`. S3 keys are exact strings: `/ghcnd-countries.txt` and `ghcnd-countries.txt` are two different keys.

**Pass test, written before asking the AI:** the script prints the file's first line, `AC Antigua and Barbuda`, and exits 0.

**AI:** Claude on claude.ai, two separate incognito chats, Opus 5.6 (Medium), same first question (`claude-chat1.md`, `claude-chat2.md`). Both gave the same first command (botocore request logging to see the URL the script really asks for) and the same fix, `Key=key.lstrip("/")`.

Run: `bash check.sh` (needs python3 and the AWS CLI; it installs boto3 1.45.10 in a throwaway venv). Evidence goes to `evidence/<run>/`: `film.txt`, `verdict.txt`, `versions.txt`, `when.txt`.

Not tested: your own bucket with credentials (there, without `s3:ListBucket` permission, a missing key comes back as AccessDenied instead of NoSuchKey, per AWS's GetObject documentation), other SDKs, URL-encoded keys from S3 event notifications, other AIs.
