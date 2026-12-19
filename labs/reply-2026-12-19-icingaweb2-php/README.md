# Icinga Web 2's Docker image with the fixed PHP

For [icingaweb2 issue 5617](https://github.com/Icinga/icingaweb2/issues/5617). Versions and settings only, no exploit code.
`bash check.sh` needs Docker and curl, about 4 minutes.

```dockerfile
FROM icinga/icingaweb2:2.14.1
USER root
RUN apt-get update && apt-get upgrade -y && rm -rf /var/lib/apt/lists/*
USER www-data
```

```bash
docker build --pull --no-cache -t icingaweb2-patched:2.14.1 .
```

## Result, 19 December 2026, 2 runs on 2 runners, the same rows in both

GitHub Actions run [50519621984](https://github.com/Abhimanyu9988/showmerit/actions/runs/50519621984).

| | Published 2.14.1 | With the Dockerfile |
| --- | --- | --- |
| PHP, asked through the web server | 8.2.36 | 8.2.37 |
| Log in with the same account | works | works |
| A wrong password | refused | refused |
| File on the `/data` volume | there | there |
| Icinga Web files (16,003), PHP extensions, user, start command | | the same |

- `latest`, `2`, `2.14` and `2.14.1` have the same content, built 25 November 2026. `main` (a snapshot) was built on 19 December at 03:36 UTC and has 8.2.37.
- 60 Debian packages change, not only PHP: Apache, glibc and ImageMagick too.
- Building again without `--no-cache` takes the apt step from Docker's cache, so it doesn't bring newer packages.

## Limits

x86-64 only, MySQL 8.4, no modules enabled. Not tested: ARM, modules, PostgreSQL, a real monitoring setup. A newer PHP doesn't prove that a site
is safe. The published image can be replaced any hour, so look at it first. `evidence/` was copied from the job log.
