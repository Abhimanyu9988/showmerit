# Which OpenTelemetry Python HTTP clients still put a presigned S3 URL's signature in a trace?

`./check.sh` needs only Docker (no AWS, no Splunk, no key, $0). Three releases of OpenTelemetry Python contrib (0.66b2,
0.66b3 and 0.67b2), five HTTP libraries and two servers, all started with `opentelemetry-instrument`. boto3 signs with
AWS's documented example key and a made-up token, and a small local server plays S3.

Cases: the server answers 200, answers 403, the connection is refused, the host name doesn't exist, the answer is too late.
Every span goes through one OpenTelemetry Collector twice: as it came, and through the mask in `collector.yaml`.

Known upstream before this lab: issue 5426 and pull request 5428 (connection errors), pull request 5270 (urllib3).

## Result, 19 Dec 2026, 2 of 2, same file hash on both machines

[Run 50473772605](https://github.com/Abhimanyu9988/showmerit/actions/runs/50473772605). "Signed value" means X-Amz-Signature,
X-Amz-Credential or X-Amz-Security-Token with a readable value, in any string of the span.

| Library or server | 0.66b2 | 0.66b3 | 0.67b2 |
| --- | --- | --- | --- |
| urllib3 2.8.1 | every request | every request | every request |
| requests 2.34.2 | every request | only when the connection fails (refused, unknown host) | same as 0.66b3 |
| httpx 0.29.0, urllib, aiohttp 3.14.5 | every request | none | none |
| Flask under gunicorn, FastAPI under uvicorn (the query of the incoming request) | yes | none | none |

- urllib3: `http.url` and `url.full`. With its default retries, a refused connection, an unknown host and a timeout also put it
  in `exception.message`, `exception.stacktrace` and the status message.
- requests: those same three exception fields, not the URL attributes. A read timeout doesn't.
- Through the mask in `collector.yaml`: 56 of 102 spans had a signed value before, 0 after, and `X-Amz-Expires` was still
  readable in all of the 96 spans that carry the URL.

The evidence was copied from the job logs. The first run, 50473369714, stopped on a mistake in drive.sh (fixed) and shows nothing.

Not tested: real S3, a library called from inside boto3, other OpenTelemetry Python releases, other instrumentations.
