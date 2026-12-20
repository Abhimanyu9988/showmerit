# CryptPad 2026.10.2 with Node.js 26.15.1

Lab for [cryptpad/cryptpad#2491](https://github.com/cryptpad/cryptpad/issues/2491). The published image has an older Node.js 26, and the fix for CVE-2026-143945 is in 26.15.1. CryptPad's Dockerfile says `node:lts-slim`, so this checks if a plain rebuild of the same version picks up the fix, and if it runs on the old data.

`bash check.sh` needs Docker, curl, jq, Node.js and Chrome. Versions and normal use only, no exploit code.
