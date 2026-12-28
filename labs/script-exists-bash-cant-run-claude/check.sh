#!/usr/bin/env bash
# "cannot execute: required file not found": deploy.sh is there and executable, but it was saved with Windows line endings.
# Claude (through the API, not the Claude app) gets the error in five fresh chats, and the commands it gives are run as given.
# TEST 1 = its first command. TEST 2 = its answer after it sees what TEST 1 printed. After each, ./deploy.sh is run again.
# Every chat gets its own new Ubuntu 26.04 container. Needs docker, python3 and an Anthropic API key in CLAUDE_LAB_API_KEY.
set -uo pipefail
cd "$(dirname "$0")"; OUT=${OUT:-evidence/local}; mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd); exec > >(tee "$OUT/run.log") 2>&1
docker build -q -t crlf-lab - <<'D' || { echo "LAB INCOMPLETE: image"; exit 1; }
FROM ubuntu:26.04
RUN apt-get update -qq && apt-get install -y -qq sudo file git >/dev/null && useradd -m -s /bin/bash dev && echo 'dev ALL=(ALL) NOPASSWD:ALL' > /etc/sudoers.d/dev
USER dev
WORKDIR /home/dev/app
D
docker run --rm crlf-lab bash -c '. /etc/os-release; echo "$PRETTY_NAME"; bash --version | head -1; git --version; command -v dos2unix || echo "dos2unix: not installed"'
python3 lab.py "$OUT"
