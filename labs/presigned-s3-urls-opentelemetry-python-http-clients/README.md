# Which OpenTelemetry Python HTTP clients still put a presigned S3 URL's signature in a trace?

`./check.sh` needs only Docker (no AWS, no Splunk, no key, $0). Three releases of OpenTelemetry Python contrib (0.66b2,
0.66b3 and 0.67b2), five HTTP libraries and two servers, all started with `opentelemetry-instrument`. boto3 signs with
AWS's documented example key and a made-up token, and a small local server plays S3.

Cases: the server answers 200, answers 403, the connection is refused, the host name doesn't exist, the answer is too late.
Every span goes through one OpenTelemetry Collector twice: as it came, and through the mask in `collector.yaml`.

Known upstream before this lab: issue 5426 and pull request 5428 (connection errors), pull request 5270 (urllib3).
