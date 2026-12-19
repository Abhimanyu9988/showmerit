---
title: "CircleCI's Python, PHP and Java Images Still Have the Old Node.js 26"
description: 'The cimg -node images for Python, PHP, Java, Go, Ruby and Android had Node.js 26.13.1 on 19 December, without the JSON.parse fix. One step gets you to 26.15.1.'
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

If your CircleCI job runs on a cimg image ending in `-node`, look at the Node.js in it, also when you never picked 26 yourself. I pulled the current Python, PHP, Java, Go, Ruby and Android ones on 19 December and got 26.13.1 every time. `cimg/node:lts` has it too. You want 26.15.1 ([what it fixes](https://nodejs.org/en/blog/vulnerability/december-2026-json-parse-vulnerability)).

CircleCI has [a fix open](https://github.com/CircleCI-Public/cimg-node/pull/562), so run `node -v` in your job first. If it's still the old one, this got me to 26.15.1 in six of the images. It's for x64, and I ran it with docker, not in a real CircleCI job:

```bash
cd /tmp
curl -fsSLO https://nodejs.org/dist/v26.15.1/node-v26.15.1-linux-x64.tar.xz
curl -fsSL https://nodejs.org/dist/v26.15.1/SHASUMS256.txt | grep ' node-v26.15.1-linux-x64.tar.xz$' | sha256sum -c -
sudo tar -xJf node-v26.15.1-linux-x64.tar.xz -C /usr/local --strip-components=1
```

Microsoft's dev container for Node 26 is behind as well, I haven't seen a fix for that one.

Your own Dockerfile with `FROM node:26` only needs `docker build --pull`. Without it I got 26.15.0 again, from an older copy on the machine.

Which tags I pulled: [CircleCI](https://github.com/Abhimanyu9988/showmerit/tree/main/labs/circleci-node-variants-node-26) and [the others](https://github.com/Abhimanyu9988/showmerit/tree/main/labs/node-26-15-1-docker-image-check).
