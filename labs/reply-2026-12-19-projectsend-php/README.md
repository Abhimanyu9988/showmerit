# Which PHP is in ProjectSend's Docker image, and can you rebuild it with the fixed one?

For [projectsend issue 1864](https://github.com/projectsend/projectsend/issues/1864). Versions and settings only, no exploit code.

## Result, 19 December 2026, 2 runs on 2 runners, the same rows in both

GitHub Actions run [50446729392](https://github.com/Abhimanyu9988/showmerit/actions/runs/50446729392). Images and digests are in `evidence/*/images.txt`.

| | Published `projectsend/projectsend:2.10.0` (same image as `latest`) | Rebuilt from tag v2.10.0 |
| --- | --- | --- |
| PHP, asked through the web server | 8.4.28 | 8.4.29 |
| Alpine | 3.24.4 | 3.25.1 |
| How PHP runs | PHP-FPM | PHP-FPM |
| OPcache JIT | off | off |
| MySQL connection | `utf8mb4` | `utf8mb4` |
| Log in with the same account | works | works |
| A wrong password (control) | refused | refused |

PHP 8.4.29 is the 8.4 release with the fixes of 17 December. The published image was built on 24 November.

On the rebuilt image, with the same database and the same storage volume, a file in the storage folder and the `APP_KEY` were still there, the
PHP extensions were the same, every app file was the same, and Docker reported it healthy.

## The rebuild, as the lab did it

```bash
mkdir projectsend-build && cd projectsend-build
git clone --depth 1 -b v2.10.0 https://github.com/projectsend/projectsend src
docker create --name ps-src projectsend/projectsend:2.10.0
docker cp ps-src:/var/www/html app
docker rm -v ps-src
mv src/docker .
docker build --pull --no-cache -f docker/production/Dockerfile --build-arg PHP_MIN_VERSION=8.4.29 -t projectsend-rebuilt:2.10.0 .
```

It's the project's own Dockerfile, unchanged. `PHP_MIN_VERSION` is its own guard: the build stops if the PHP it gets is older. Asked for 8.4.99,
it refused. Then put the new name in `image:` and recreate the container.

## Limits

- Settings as the image comes, with the environment of the project's own `compose.example.yaml`. Your own config can differ.
- Reading settings doesn't prove that a site is safe, and the release has 15 security fixes. Only what the five critical ones need was looked at.
- x86-64 only. Not tested: ARM, uploads and downloads through the browser, LDAP, mail, the virus scanner, PostgreSQL.
- The published image can be replaced any hour. Look at it again first.

Three earlier runs don't count: 50446100833 and 50446247117 only looked at how the image is built, and in 50446399224 the probe and the login check were broken.
`evidence/` was copied from the job log; `results.tsv` has the SHA-256 the lab printed.
