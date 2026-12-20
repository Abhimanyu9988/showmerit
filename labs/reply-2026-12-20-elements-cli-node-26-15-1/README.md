# elements-cli with Node.js 26.15.1

Lab for [skriptfabrik/elements-cli#245](https://github.com/skriptfabrik/elements-cli/issues/245). The published image has an older Node.js 26, and the fix for CVE-2026-143945 is in 26.15.1. The Dockerfile says `node:26-alpine`, so this checks if building the same release again picks up the fix.

`bash check.sh` needs Docker, git, curl and jq. Versions and normal use only, no exploit code.
