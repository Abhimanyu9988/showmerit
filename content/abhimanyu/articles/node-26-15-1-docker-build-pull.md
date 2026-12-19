---
title: "docker build Didn't Pick Up the Node.js 26.15.1 Fix"
description: 'docker build can keep the old node:26, even with --no-cache. docker build --pull gets 26.15.1. Plus what was in each Node.js image on 19 December.'
date: '2026-12-19'
author: Abhimanyu Bajaj
tags:
- nodejs
- docker
- security
- upgrades
lab_url: https://github.com/Abhimanyu9988/showmerit/tree/main/labs/node-26-15-1-docker-image-check
evidence_url: https://github.com/Abhimanyu9988/showmerit/tree/main/labs/node-26-15-1-docker-image-check/evidence/2026-12-19
laptop_text: Pulls 23 Node.js image tags and reads the version inside, then rebuilds an old node:26 five ways to see which ones get
  the fix. Reads version numbers only, no exploit code. Free, no cloud account. Needs Docker, curl and Python 3; took
  under 7 minutes on a GitHub runner.
---

docker build will happily use the `node:26` you already have. I ran it with an older one on the machine and still had 26.15.0 after, with `--no-cache` too. With `--pull` it's 26.15.1, that's the one with the [JSON.parse fix](https://nodejs.org/en/blog/vulnerability/december-2026-json-parse-vulnerability).

```bash
docker build --pull -t my-app .
```

Same for Compose, `docker compose build --pull` and then `up -d`.

CircleCI's `cimg/node:lts` didn't have the fix at all, no idea when they update that one. Microsoft's dev container for 26 didn't either.

What was in them on 19 December:

| Image | Node.js |
| --- | --- |
| `node:26`, `node:lts`, `node:latest` | 26.15.1 |
| `node:26-slim`, `node:26-alpine` | 26.15.1 |
| `node:26.14` | 26.14.0, old |
| `node:26.13` | 26.13.1, old |
| `cimg/node:current`, `cimg/node:26.15.1` | 26.15.1 |
| `cimg/node:lts` | 26.13.1, old |
| `mcr.microsoft.com/devcontainers/javascript-node:26` | 26.13.1, old |
| `mcr.microsoft.com/devcontainers/typescript-node:26` | 26.13.1, old |
| `public.ecr.aws/lambda/nodejs:26` | 26.15.1 |
| `gcr.io/distroless/nodejs26-debian13` | 26.15.1 |
| `cgr.dev/chainguard/node:latest` | 26.15.1 |
| `node:24`, `node:22` | don't have the bug |

[What I ran](https://github.com/Abhimanyu9988/showmerit/tree/main/labs/node-26-15-1-docker-image-check)
