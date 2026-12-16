#!/usr/bin/env bash
# Before you upgrade to Kubernetes 1.38: look for any of the 31 feature gates that 1.38.0 no longer knows
# (measured in this lab, evidence/v1.38.0/run1/gates-removed-apiserver.txt) in your own files.
# Usage: bash find-removed-gates.sh <folder or file>...   e.g. your Terraform, kubeadm, kind, Helm values or node configs
set -uo pipefail
list="$(dirname "$0")/evidence/v1.38.0/run1/gates-removed-apiserver.txt"
[ $# -gt 0 ] || { echo "usage: $0 <folder or file>..."; exit 2; }
pattern=$(paste -sd'|' "$list")
if grep -rnwE "$pattern" "$@"; then echo; echo "Remove these gates (or their --feature-gates entries) before the 1.38 upgrade."; exit 1; fi
echo "None of the $(wc -l < "$list") removed gates found."
