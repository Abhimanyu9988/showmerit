#!/usr/bin/env bash
# Anthropic says (support article "Removing a fraud prevention test from Claude", 29 Dec 2026) that Claude Desktop
# 20.3155.2 on the stable channel removes the inactive code of a test it has turned off, and that Linux users who
# installed with apt get it with "sudo apt update && sudo apt upgrade".
# Question: on a clean Ubuntu 24.04, does that command move Claude Desktop from 20.3155.1 to 20.3155.2, and what
# changes in the package? Everything comes from Anthropic's own apt repository on downloads.claude.ai, set up
# exactly as https://code.claude.com/docs/en/desktop-linux says. The app is installed, never started or signed in.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
OUT=${OUT:-evidence/local}; case $OUT in /*) ;; *) OUT=$HERE/$OUT;; esac
mkdir -p "$OUT"; date -u +"start %F %T UTC" > "$OUT/when.txt"
IMG=ubuntu:24.04
docker pull -q $IMG >/dev/null; echo "$IMG $(docker image inspect $IMG --format '{{index .RepoDigests 0}}')" > "$OUT/image.txt"
docker run --rm -v "$HERE:/lab:ro" -v "$OUT:/out" $IMG bash /lab/inside.sh
echo "exit $?" >> "$OUT/when.txt"; date -u +"end %F %T UTC" >> "$OUT/when.txt"
cat "$OUT/results.tsv"
