# Which Docker images still have the Node.js 26 JSON.parse bug?

Node.js 26.15.1 (17 December 2026) fixes CVE-2026-143945. Every earlier 26.x is affected, 24 and 22 are not:
https://nodejs.org/en/blog/vulnerability/december-2026-json-parse-vulnerability

`bash check.sh` pulls each image and asks it for its Node.js version. It only reads version numbers. An affected
version in an app's image doesn't prove that the app can be attacked.
