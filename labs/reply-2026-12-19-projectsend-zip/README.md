# Rebuild ProjectSend's Docker image from its release zip, with the fixed PHP

For [projectsend issue 1864](https://github.com/projectsend/projectsend/issues/1864). Versions and settings only, no exploit code.

ProjectSend's own [Dockerfile](https://github.com/projectsend/projectsend/blob/main/docker/production/Dockerfile) says how it's meant to be
built: unpack a release zip, put the docker files beside it, build from there. This lab does exactly that for 2.10.0.

```bash
curl -LO https://github.com/projectsend/projectsend/releases/download/v2.10.0/projectsend-2.10.0.zip
unzip -q projectsend-2.10.0.zip -d app
git clone --depth 1 -b v2.10.0 https://github.com/projectsend/projectsend src && mv src/docker .
docker build --pull --no-cache -f docker/production/Dockerfile --build-arg PHP_MIN_VERSION=8.4.29 -t projectsend-rebuilt:2.10.0 .
```

## Result, 19 December 2026, 2 runs on 2 runners, the same rows in both

GitHub Actions run [50461084493](https://github.com/Abhimanyu9988/showmerit/actions/runs/50461084493).

| | Published 2.10.0 (same as `latest`) | Rebuilt |
| --- | --- | --- |
| PHP, asked through the web server | 8.4.28 | 8.4.29 |
| Log in with the same account | works | works |
| File and `APP_KEY` on the same volume | there | there |
| App files, PHP extensions | | the same |

With `PHP_MIN_VERSION=8.4.99` the build stopped, so that check works.

## Limits

x86-64 only. Not tested: ARM, uploads and downloads through the browser, LDAP, mail, the virus scanner, PostgreSQL. A newer PHP doesn't
prove that a site is safe. The published image can be replaced any hour, so look at it first.
`evidence/` was copied from the job log.
