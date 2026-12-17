#!/usr/bin/env bash
# Which Argo CD tags have the HPA grace window (PR 31114)? Reads health_hpa.go at each tag from GitHub, changes nothing.
# Needs curl and sha256sum. Output: evidence dir (fix-in-tags.tsv, health_hpa-<tag>.go for the last tag without it and the first with it)
set -uo pipefail
cd "$(dirname "$0")"
OUT=${OUT:-evidence/local}; mkdir -p "$OUT"
F=gitops-engine/pkg/health/health_hpa.go
TAGS=${TAGS:-"v3.4.16 v3.5.10 v3.5.11 v3.5.12 v3.5.13 v3.5.14 v3.6.4 v3.6.5 v3.6.6 v3.6.7 v3.6.8"}
printf 'tag\tcommit_date\tfile_sha256\tgrace_window_lines\n' | tee "$OUT/fix-in-tags.tsv"
for t in $TAGS; do
  if ! curl -fsSL "https://raw.githubusercontent.com/argoproj/argo-cd/$t/$F" -o "$OUT/health_hpa-$t.go" 2>/dev/null; then
    rm -f "$OUT/health_hpa-$t.go"; printf '%s\tno such tag\t-\t-\n' "$t" | tee -a "$OUT/fix-in-tags.tsv"; continue
  fi
  d=$(curl -fsSL ${GITHUB_TOKEN:+-H "Authorization: Bearer $GITHUB_TOKEN"} "https://api.github.com/repos/argoproj/argo-cd/commits/$t" 2>/dev/null | python3 -c 'import json,sys; print(json.load(sys.stdin)["commit"]["committer"]["date"])' 2>/dev/null || echo unknown)
  n=$(grep -ciE 'grace|lastTransitionTime' "$OUT/health_hpa-$t.go")
  printf '%s\t%s\t%s\t%s\n' "$t" "$d" "$(sha256sum < "$OUT/health_hpa-$t.go" | cut -c1-16)" "$n" | tee -a "$OUT/fix-in-tags.tsv"
done
for t in $TAGS; do case "$t" in v3.5.10|v3.5.12|v3.6.6) ;; *) rm -f "$OUT/health_hpa-$t.go";; esac; done
