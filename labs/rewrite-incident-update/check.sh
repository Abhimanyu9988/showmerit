#!/usr/bin/env bash
# One made-up incident update, three prompts, six models, five new chats for each. Scoring: SCORING.md (written first).
# Needs python3 and the keys CLAUDE_LAB_API_KEY, OPENAI_LAB_API_KEY, GEMINI_LAB_API_KEY.
set -uo pipefail
cd "$(dirname "$0")"; OUT=${OUT:-evidence/local}; mkdir -p "$OUT"; date -u | tee "$OUT/result.txt"; python3 lab.py "$OUT" | tee -a "$OUT/result.txt"
