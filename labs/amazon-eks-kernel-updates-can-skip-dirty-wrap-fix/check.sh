#!/usr/bin/env bash
# On Amazon Linux 2023, which dnf command installs the kernel6.12 fix for CVE-2026-145930, with and without the kernel
# versionlock that the EKS AL2023 image build sets? Package step only, in official amazonlinux containers: nothing is
# booted and no EC2 instance or EKS node is used. Needs Docker and curl on x86_64. Free, no AWS account. No exploit code.
set -euo pipefail
cd "$(dirname "$0")"
OUT=${OUT:-evidence/local}; mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd)
exec > >(tee "$OUT/run.log") 2>&1
export ADVISORY=ALAS2023-2026-3660 ADVISORY_REL=2023.12.20261218 START=6.12.120-145.219.amzn2023
FIXED=6.12.120-145.220.amzn2023
BEFORE=amazonlinux:2023.12.20261217.0 AFTER=amazonlinux:2023.12.20261219.0
date -u +"start %FT%TZ"
fixed() { [ -n "$1" ] && [ "$(printf '%s\n%s\n' "$FIXED" "$1" | sort -V | head -1)" = "$FIXED" ] && echo yes || echo no; }
printf 'image\tlock\tcommand\trepo_version\tstart\tend\tfix_installed\tnothing_to_do\texit\n' > "$OUT/results.tsv"
: > "$OUT/images.txt"
for i in $BEFORE $AFTER; do
  for t in 1 2 3 4 5; do docker pull -q "$i" >/dev/null && break; [ $t = 5 ] && exit 1; sleep $((t*10)); done
  docker image inspect -f "$i {{index .RepoDigests 0}} created {{.Created}}" "$i" | tee -a "$OUT/images.txt"
done
g() { sed -n "s/^RESULT $1=//p" "$F"; }
one() { # image lock step
  F="$OUT/$(echo "$1" | sed 's/.*:2023\.12\.//;s/\.0$//')-$2-$3.txt"
  echo; echo "== $1, $2, $3"
  docker run --rm -e ADVISORY -e ADVISORY_REL -e START -v "$PWD/in-container.sh:/l.sh:ro" "$1" bash /l.sh "$2" "$3" | tee "$F"
  [ "$(g start)" = "$START" ] || { echo "LAB FAILED: wrong starting kernel"; exit 1; }
  local n; n=$(g kernel_locks)
  if [ "$2" = locked ]; then [ "$n" -ge 1 ]; else [ "$n" = 0 ]; fi || { echo "LAB FAILED: lock state $n"; exit 1; }
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$(g repo_version)" "$(g start)" "$(g end)" "$(fixed "$(g end)")" "$(g nothing_to_do)" "$(g exit)" >> "$OUT/results.tsv"
}
for l in unlocked locked; do for s in plain latest advisory; do one $BEFORE $l $s; done; done
for l in unlocked locked; do one $AFTER $l plain; done    # control: the image that already points at the fixed repository

echo; echo "== AWS's public files, read now"
curl -fsS --retry 3 https://raw.githubusercontent.com/awslabs/amazon-eks-ami/main/templates/al2023/provisioners/install-worker.sh | grep -n "versionlock 'kernel" | tee "$OUT/eks-build-lock.txt"
curl -fsS --retry 3 -o "$OUT/changelog.tmp" https://raw.githubusercontent.com/awslabs/amazon-eks-ami/main/CHANGELOG.md
{ grep -m1 '^# AMI Release' "$OUT/changelog.tmp"; grep -m1 -o 'al2023-ami-minimal-[0-9.]*-kernel-6.12-x86_64' "$OUT/changelog.tmp"; } | tee "$OUT/eks-newest-image.txt"
rm -f "$OUT/changelog.tmp"
echo; column -t -s $'\t' "$OUT/results.tsv"
date -u +"end %FT%TZ"
