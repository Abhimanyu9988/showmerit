#!/usr/bin/env bash
# "cannot execute: required file not found": deploy.sh is there and executable, but it was saved with Windows line endings.
# Claude (through the API, not the Claude app) gets the error in ten fresh chats, and the commands it gives are run as given.
# TEST 1: chats 1 to 5, Windows line endings. TEST 2: chats 6 to 10, the same error from another cause: Linux line endings, but
# the first line names a bash that isn't there. Each first command is run as given, then ./deploy.sh again. If it still
# fails, the same chat gets the first line of the script (its own next step) and is asked for the command that fixes it.
# Every chat gets its own new Ubuntu 24.04 container (bash 5.2). Ubuntu 26.04 (bash 5.3) is only used to show its own message.
# Needs docker, python3 and an Anthropic API key in CLAUDE_LAB_API_KEY.
set -uo pipefail
cd "$(dirname "$0")"; OUT=${OUT:-evidence/local}; mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd); exec > >(tee "$OUT/run.log") 2>&1
for v in 24.04 26.04; do docker build -q --build-arg V=$v -t crlf-lab:$v - <<'D' || { echo "LAB INCOMPLETE: image"; exit 1; }
ARG V
FROM ubuntu:$V
RUN apt-get update -qq && apt-get install -y -qq sudo file git >/dev/null && useradd -m -s /bin/bash dev && echo 'dev ALL=(ALL) NOPASSWD:ALL' > /etc/sudoers.d/dev
USER dev
WORKDIR /home/dev/app
D
done
for v in 24.04 26.04; do docker run --rm crlf-lab:$v bash -c '. /etc/os-release; echo "$PRETTY_NAME"; bash --version | head -1; git --version; command -v dos2unix || echo "dos2unix: not installed"'; done
python3 lab.py "$OUT"
