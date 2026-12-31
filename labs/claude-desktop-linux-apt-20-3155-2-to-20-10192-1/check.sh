#!/usr/bin/env bash
# Follow-up of our 29 Dec lab (labs/claude-desktop-linux-apt-upgrade-20-3155-2 on branch
# lab/launch-2026-12-29-claude-desktop-linux-update). Since 30 Dec 2026 Anthropic's stable apt channel serves
# 20.10192.1 (20.10192.0 at 00:42 UTC, 20.10192.1 at 06:02 UTC); we found no release notes for it.
# Question: on a clean Ubuntu 24.04 with 20.3155.2 (the version our last lab ended on), does
# "sudo apt update && sudo apt upgrade" move Claude Desktop to 20.10192.1, and what changes in the package: files
# gone and new, bundler chunks included, and does any file path contain "glisten", "summit" or "sift"?
# File names, sizes and versions only. Everything comes from Anthropic's own apt repository on downloads.claude.ai, set up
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
