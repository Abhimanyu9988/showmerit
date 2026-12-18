---
title: "docker build Didn't Pick Up the Node.js 26.15.1 Fix"
description: 'Rebuilding FROM node:26 can leave you on 26.15.0, even with --no-cache. docker build --pull gets 26.15.1. Plus the image tags that still had an old version.'
date: '2026-12-22'
author: Abhimanyu Bajaj
tags:
- nodejs
- docker
- security
- upgrades
lab_url: https://github.com/Abhimanyu9988/showmerit/tree/main/labs/node-26-15-1-docker-image-check
evidence_url: https://github.com/Abhimanyu9988/showmerit/tree/main/labs/node-26-15-1-docker-image-check/evidence/2026-12-18
laptop_text: Pulls 23 Node.js image tags and reads the version inside, then rebuilds an old node:26 five ways to see which ones get
  the fix. Reads version numbers only, no exploit code. Free, no cloud account. Needs Docker, curl and Python 3; took
  under 7 minutes on a GitHub runner.
---

If you have `FROM node:26` in a Dockerfile and rebuild it today to get the `JSON.parse()` fix, check the version before you deploy. Mine still had 26.15.0 in it after `docker build`, after `docker build --no-cache` and after `docker compose up --build`, because the older `node:26` was already on the machine (I put it there for this test, yours would be from an earlier build) and Docker doesn't go looking for a newer one unless you ask:

```bash
docker build --pull -t my-app .
docker compose build --pull     # then: docker compose up -d
```

Both gave me 26.15.1. `--no-cache` only reruns the steps in your Dockerfile, which is in [Docker's docs](https://docs.docker.com/build/building/best-practices/) but easy to get wrong from the name.

A container that's already running has to be replaced as well. I pulled the new image and did a `docker restart` and it was still on 26.15.0.

```bash
docker exec my-app node --version
```

What it fixes: someone who can send JSON to your app can crash it, and in some setups run code on the server. It's every 26 before 26.15.1, and 24 and 22 don't have the bug ([Node.js](https://nodejs.org/en/blog/vulnerability/december-2026-json-parse-vulnerability)).

## Tags where --pull doesn't help

Looked at on 18 December, so try yours again:

- `cimg/node:lts` from CircleCI had 26.13.1, use `cimg/node:26.15.1`
- `mcr.microsoft.com/devcontainers/javascript-node:26` and `typescript-node:26` had 26.13.1
- `node:26.14` and `node:26.13` stay on 26.14.0 and 26.13.1 since they're pinned, so change the number

The normal ones were fine: `node:26`, `node:lts`, slim, alpine, AWS Lambda's `nodejs:26`, distroless, Chainguard.

One more if you have a script or a bot that decides which updates are urgent. Node's [release list](https://nodejs.org/dist/index.json) has 26.15.1 down as `"security": false`, so a script that goes by that field can skip it. There's [an issue open](https://github.com/nodejs/nodejs-dist-indexer/issues/123).

[Script](https://github.com/Abhimanyu9988/showmerit/tree/main/labs/node-26-15-1-docker-image-check) and [run](https://github.com/Abhimanyu9988/showmerit/actions/runs/50354910242). It only reads version numbers.
