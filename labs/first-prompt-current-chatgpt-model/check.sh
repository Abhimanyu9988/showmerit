#!/usr/bin/env bash
cd "$(dirname "$0")"; OUT=${OUT:-evidence/local}; mkdir -p "$OUT"; python3 lab.py | tee "$OUT/result.txt"
