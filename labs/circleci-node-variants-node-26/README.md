# CircleCI's images and Node.js 26.15.1 (CVE-2026-143945): which ones still have the old Node.js?

Node.js 26.15.1 (17 December 2026) fixes a critical bug in `JSON.parse()`. Every earlier 26.x is affected, 24 and 22 are not:
https://nodejs.org/en/blog/vulnerability/december-2026-json-parse-vulnerability

`bash check.sh` (needs Docker and curl, no cloud account) reads the Node.js version inside 31 image tags, then runs `step.sh`
in six of them, which puts 26.15.1 over the old one with the checksum from nodejs.org. It reads version numbers only.
Nothing here triggers the bug.

## Result, 19 December 2026, 12:14 to 12:36 UTC
Two machines, all three files identical on both: https://github.com/Abhimanyu9988/showmerit/actions/runs/50486022617

| Tags | Node.js inside |
|---|---|
| `cimg/node:lts`, `cimg/node:lts-browsers` | 26.13.1, affected |
| `-node` tags of `cimg/python` 3.14, 3.15; `go` 1.26, 1.27; `php` 8.2 to 8.6; `openjdk` 8.0, 11.0, 17.0, 21.0, 25.0, 27.0; `ruby` 3.3, 3.4, 4.0; `rust` 1.100; `android` 2026.12; and `cimg/python:3.14-browsers` | 26.13.1, affected |
| `cimg/aws`, `cimg/gcp`, `cimg/azure`, all 2026.11 | 26.13.0, affected |
| Microsoft's `javascript-node:26` and `typescript-node:26` dev containers | 26.13.1, affected |
| `cimg/node:current`, `cimg/node:26.15.1`, `cimg/deploy:2026.12-node` | 26.15.1, fixed |

`step.sh` brought all six images it was tried in (python 3.14, php 8.5, openjdk 21.0, ruby 3.4, go 1.27, `cimg/node:lts`) from
26.13.1 to 26.15.1.

CircleCI is on it: open pull requests of 18 December move `lts` (https://github.com/CircleCI-Public/cimg-node/pull/562) and rebuild
the others, for example https://github.com/CircleCI-Public/cimg-python/pull/332 . These tags can change any hour, so run it again.

An old version inside an image doesn't prove that a job using it can be attacked.
Not tested: arm64, and a real CircleCI job.
