#!/usr/bin/env bash
# Follow-up of our 31 Dec lab (labs/claude-desktop-linux-apt-20-3155-2-to-20-10192-1 on branch
# lab/launch-2026-12-31-claude-desktop-20-10192-1). On 31 Dec 2026, 18:16 UTC, Anthropic's stable apt channel added
# 20.12914.0 (signed index dated 31 Dec 18:16:06 UTC); we found no release notes for it.
# Question: on a clean Ubuntu 24.04 with 20.10192.1 (the version our last lab ended on), does
# "sudo apt update && sudo apt upgrade" move Claude Desktop to 20.12914.0, and what changes in the package: files
# gone and new, bundler chunks included, and does any file path contain "glisten", "summit" or "sift"?
# Same scripts and same base image digest as the 31 Dec lab; only the two versions and their pins changed.
# File names, sizes and versions only. Everything comes from Anthropic's own apt repository on downloads.claude.ai, set up
# exactly as https://code.claude.com/docs/en/desktop-linux says. The app is installed, never started or signed in.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
OUT=${OUT:-evidence/local}; case $OUT in /*) ;; *) OUT=$HERE/$OUT;; esac
mkdir -p "$OUT"; date -u +"start %F %T UTC" > "$OUT/when.txt"
IMG=ubuntu:24.04@sha256:541f4bc68ba6724c7bbf055e3f8e9fd1be134f690a5521a22e7904249ed82f09   # the digest of our 31 Dec runs
docker pull -q $IMG >/dev/null; echo "$IMG" > "$OUT/image.txt"
docker run --rm -v "$HERE:/lab:ro" -v "$OUT:/out" $IMG bash /lab/inside.sh
echo "exit $?" >> "$OUT/when.txt"; date -u +"end %F %T UTC" >> "$OUT/when.txt"
cat "$OUT/results.tsv"
