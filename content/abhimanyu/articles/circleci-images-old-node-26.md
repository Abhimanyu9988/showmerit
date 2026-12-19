---
title: "CircleCI's Python, PHP and Java Images: Is Your Node.js 26 Fixed?"
description: 'The cimg -node images I pulled for Python, PHP, Java, Ruby and Go had Node.js 26.13.1 on 19 December, without the fix for CVE-2026-143945. How to check yours, and a step that gets you 26.15.1.'
date: '2026-12-19'
author: Abhimanyu Bajaj
tags:
- nodejs
- docker
- security
- upgrades
lab_url: https://github.com/Abhimanyu9988/showmerit/tree/main/labs/circleci-node-variants-node-26
evidence_url: https://github.com/Abhimanyu9988/showmerit/tree/main/labs/circleci-node-variants-node-26/evidence/2026-12-19
laptop_text: Reads the Node.js version inside 31 image tags, then puts 26.15.1 over the old one in six of them. Reads version
  numbers only, no exploit code. No cloud account. Needs Docker and curl.
---

```
cimg/python:3.14-node    v26.13.1
cimg/php:8.5-node        v26.13.1
cimg/openjdk:21.0-node   v26.13.1
cimg/ruby:3.4-node       v26.13.1
cimg/go:1.27-node        v26.13.1
```

That's the Node.js inside CircleCI's images when I pulled them on 19 December 2026. The fix for CVE-2026-143945, a critical bug in JSON.parse, [is in 26.15.1](https://nodejs.org/en/blog/vulnerability/december-2026-json-parse-vulnerability).

Run `node -v` in your job. If you get 26.13.1 too, this puts the fixed version over it:

```bash
set -euo pipefail
cd /tmp
curl -fsSLO https://nodejs.org/dist/v26.15.1/node-v26.15.1-linux-x64.tar.xz
curl -fsSL https://nodejs.org/dist/v26.15.1/SHASUMS256.txt | grep ' node-v26.15.1-linux-x64.tar.xz$' | sha256sum -c -
sudo tar -xJf node-v26.15.1-linux-x64.tar.xz -C /usr/local --strip-components=1 --no-same-owner
node -v
```

It's for x64, and only for a CI job that's thrown away after, not your laptop or a server. I ran it with docker in the five above and in `cimg/node:lts`, not in a real CircleCI job.

CircleCI has pull requests open to update the images ([this one](https://github.com/CircleCI-Public/cimg-node/pull/562) is for `cimg/node:lts`). The tags keep their names when that happens, so you'll need `node -v` again to see which one you got. Take the step out then, or it'll put 26.15.1 over newer versions later.

If you build your own image `FROM node:26`, use `docker build --pull`. Without it I got 26.15.0 again, from an older copy on the machine.

The other tags I pulled are [in the lab](https://github.com/Abhimanyu9988/showmerit/tree/main/labs/circleci-node-variants-node-26). Claude helped with the lab and this text.
