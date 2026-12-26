#!/usr/bin/env bash
cd "$(dirname "$0")"; OUT=${OUT:-evidence/local}; mkdir -p "$OUT"; case $OUT in *run2) exit 0;; esac; python3 why.py | tee "$OUT/result.txt"
