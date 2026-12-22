#!/usr/bin/env bash
# Which desktop apps have the fix for CVE-2026-143945 (JSON.parse in V8)? Reads versions and public source files only. No exploit code.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
OUT=${OUT:-evidence/local}; case $OUT in /*) ;; *) OUT=$HERE/$OUT;; esac
mkdir -p "$OUT"; command -v 7z >/dev/null || sudo apt-get install -yq p7zip-full >/dev/null 2>&1
OUT=$OUT python3 "$HERE/check.py"
