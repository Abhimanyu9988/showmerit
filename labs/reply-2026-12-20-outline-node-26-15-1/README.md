# Outline 1.13.0 with Node.js 26.15.1

Lab for [outline/outline#15121](https://github.com/outline/outline/issues/15121). The published `outlinewiki/outline:1.13.0` image runs Node.js 26.13.1, and the fix for CVE-2026-143945 is in 26.15.1. This checks if a self-hoster can stay on 1.13.0 and change only Node.js with a two-line Dockerfile.

`bash check.sh` needs Docker, curl and jq. It starts the published image, makes a workspace and a document, swaps in the patched image over the same data, and goes back. Versions and normal use only, no exploit code.
