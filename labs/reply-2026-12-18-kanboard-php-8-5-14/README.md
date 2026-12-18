# Kanboard's Docker image and the PHP fixes of 17 December 2026

For https://github.com/kanboard/kanboard/issues/6075. Reads settings and versions only, no exploit code. No cloud account.

1. Which PHP `kanboard/kanboard:v1.2.59` ships, how it runs (Apache module or FPM), and the settings the five critical fixes depend on.
2. Which `php85` version each Alpine branch offers today.
3. Whether `apk upgrade` on the same image, or the same Dockerfile on Alpine 3.25, gives a fixed PHP, and whether an existing project is still there after the switch.

```bash
bash check.sh
```

Needs Docker, git and curl. Output goes to `evidence/local/`.

The first run, 50280917094, doesn't count for the settings: nginx in this image serves only a few PHP files by name, so the probe got a 404.
