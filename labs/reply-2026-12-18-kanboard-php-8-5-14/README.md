# Kanboard's Docker image and PHP 8.5.14

For https://github.com/kanboard/kanboard/issues/6075. Versions only, no exploit code, no cloud account.

1. Which PHP `kanboard/kanboard:v1.2.59` ships, and which `php85` package each Alpine branch offers today.
2. Whether `apk upgrade` on that image gives 8.5.14.
3. Whether Kanboard's own Dockerfile builds on Alpine 3.25, starts, and still has a project made with the old image (SQLite, same data volume).

```bash
bash check.sh
```

Needs Docker, git and curl. Output goes to `evidence/local/`.

## Result

GitHub Actions run [50281949914](https://github.com/Abhimanyu9988/showmerit/actions/runs/50281949914), 18 December 2026, two runners, the same in both.

- `v1.2.59` is on Alpine 3.24.4 with PHP 8.5.13. Alpine 3.24 still offered `php85-8.5.13-r0` that day, so `apk upgrade` changed nothing.
- Alpine 3.25 offered `php85-8.5.14-r0`. The Dockerfile of `v1.2.59` with only `FROM alpine:3.25` changed built, started with PHP 8.5.14, and still had the test project.

Not tested: Kanboard's own test suite, plugins, MySQL or Postgres, arm images.
