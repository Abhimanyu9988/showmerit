---
title: "cimg/node:lts Still Doesn't Have the Node.js 26.15.1 Fix"
description: 'cimg/node:lts and the Microsoft dev container for Node 26 were still on 26.13.1 on 19 December. And docker build can keep an old node:26 unless you add --pull.'
date: '2026-12-19'
author: Abhimanyu Bajaj
tags:
- nodejs
- docker
- security
- upgrades
lab_url: https://github.com/Abhimanyu9988/showmerit/tree/main/labs/node-26-15-1-docker-image-check
evidence_url: https://github.com/Abhimanyu9988/showmerit/tree/main/labs/node-26-15-1-docker-image-check/evidence/2026-12-19
laptop_text: Pulls 23 Node.js image tags and reads the version inside, then tries docker run, docker build and docker compose on an old
  local node:26, with and without --pull, to see which ones get the fix. Reads version numbers only, no exploit code. No cloud
  account. Needs Docker, curl and Python 3; took under 9 minutes on a GitHub runner.
---

CircleCI's `cimg/node:lts` and Microsoft's dev container for Node 26 were both still on 26.13.1 on 19 December, you want 26.15.1 ([what it fixes](https://nodejs.org/en/blog/vulnerability/december-2026-json-parse-vulnerability)). No idea when they update them. On CircleCI you can switch to `cimg/node:26.15.1`, for the dev container I haven't found a fixed one.

`node:26` and `node:lts` have it. But docker build uses the `node:26` you already have, so I ran it with an older one on the machine and still had 26.15.0 after, with `--no-cache` too. `--pull` got me the new one.

```bash
docker build --pull -t my-app .
```

24 and 22 don't have the bug.

All the tags I looked at are in [this list](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/node-26-15-1-docker-image-check/evidence/2026-12-19/run1/images.tsv), and [the script](https://github.com/Abhimanyu9988/showmerit/tree/main/labs/node-26-15-1-docker-image-check) is there if you want to try your own.
