# Invoice Ninja's Docker image and PHP 8.5.14

Question: [invoiceninja/dockerfiles#912](https://github.com/invoiceninja/dockerfiles/issues/912), opened 19 December 2026. Which PHP does the published image have, is the JIT on, and what can you do before a new image is out?

Read on 19 December 2026, 21:13 to 21:21 UTC, on two separate amd64 runners. The result tables are identical: [run 50540419124](https://github.com/Abhimanyu9988/showmerit/actions/runs/50540419124).

| What | PHP | JIT in the web process |
|---|---|---|
| `invoiceninja/invoiceninja-debian:latest` (5.14.1, pushed 27 November) | 8.5.13 | on |
| the same image with a file `zz-jit-off.ini` | 8.5.13 | off |
| their Dockerfile, built that day | 8.5.14 | on |

Their own Compose file, started with the published image, then rebuilt in place:

```bash
docker compose build --pull app
docker compose up -d
```

The app went from PHP 8.5.13 to 8.5.14, stayed on 5.14.1, its health check was green and the one user was still there.

The setting comes from `/usr/local/etc/php/conf.d/invoiceninja.ini` in the image (`opcache.jit=tracing`). `zz-jit-off.ini` has one line, `opcache.jit=disable`.

Versions and settings only, no exploit code. Not tested: arm64, the older `invoiceninja/invoiceninja` image, a site with real invoices, PDF output.

Run it: `bash check.sh` (Docker, git, curl, jq, about 7 minutes).
