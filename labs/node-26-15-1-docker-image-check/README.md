# Node.js 26.15.1: is your Docker image fixed, and does a rebuild get the fix?

Node.js 26.15.1 (17 December 2026) fixes CVE-2026-143945 in `JSON.parse()`. Every earlier 26.x is affected, 24 and 22 are not:
https://nodejs.org/en/blog/vulnerability/december-2026-json-parse-vulnerability

`bash check.sh` (needs Docker, curl and python3, no cloud account) does four things:

1. Pulls the images people build on and asks each one for its Node.js version.
2. Puts an old `node:26` on the machine and checks whether `docker run`, `docker build`, `docker compose up --build`,
   `docker build --no-cache` and `docker build --pull` move it to the fixed version.
3. Reads the `security` flag of the newest 26.x releases in Node.js's own release list, `dist/index.json`.
4. Lists the Node.js 26 versions that are already on a GitHub-hosted runner, when it runs on one.

It only reads version numbers and settings. Nothing here triggers the bug.
