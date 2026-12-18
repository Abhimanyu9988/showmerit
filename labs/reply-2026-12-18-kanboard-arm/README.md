# Kanboard's Dockerfile on Alpine 3.25: which platforms get PHP 8.5.14

For https://github.com/kanboard/kanboard/issues/6075. Versions only, no exploit code, no cloud account.

1. Which PHP `kanboard/kanboard:v1.2.59` ships.
2. Which `php85` package Alpine 3.24 and 3.25 offer for each processor type, from Alpine's own package index files.
3. Which PHP comes out when the Dockerfile of `v1.2.59` is built on `alpine:3.25`, for linux/amd64 and linux/arm64, and whether the login page answers.

```bash
bash check.sh
```

Needs Docker with buildx, git and curl. The arm64 build runs under emulation (QEMU). Output goes to `evidence/local/`.
