# Kanboard's Docker image and PHP 8.5.14

For https://github.com/kanboard/kanboard/issues/6075. Versions only, no exploit code, no cloud account.

1. Which PHP `kanboard/kanboard:v1.2.59` ships, and which `php85` package each Alpine branch offers today.
2. Whether `apk upgrade` on that image gives 8.5.14.
3. Whether Kanboard's own Dockerfile builds on Alpine 3.25, starts, and still has a project made with the old image (SQLite, same data volume).

```bash
bash check.sh
```

Needs Docker, git and curl. Output goes to `evidence/local/`.
