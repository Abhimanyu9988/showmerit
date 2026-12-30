#!/usr/bin/env bash
# glibc advisory GLIBC-SA-2026-0033 (CVE-2026-136270, OUTPUT_CHARSET, fixed 8 Dec 2026):
# does each official Ubuntu, Debian, Python and Node Docker image, pulled today, already carry the fixed libc6,
# and does one `apt-get install --only-upgrade libc6` bring it there?
# Reads package versions only. There is no exploit code here. Needs Docker. No cloud account, no sign-up, no key.
set -euo pipefail
cd "$(dirname "$0")"
OUT=${OUT:-evidence/local}; mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd)
R=$OUT/results.tsv; : >"$R"; : >"$OUT/images.txt"
exec > >(tee "$OUT/run.log") 2>&1
date -u +"start %FT%TZ"
row() { printf '%s\t%s\t%s\n' "$1" "$2" "$3" | tee -a "$R"; }

# Fixed libc6 versions, as the makers list them:
#   Ubuntu USN-9730-1 (8 Dec 2026): https://ubuntu.com/security/notices/USN-9730-1
#   Debian DSA-6693-1 and tracker:  https://security-tracker.debian.org/tracker/CVE-2026-136270
fixed_for() {
  case "$1" in
    jammy) echo 2.35-0ubuntu3.19 ;; noble) echo 2.39-0ubuntu8.13 ;;
    resolute) echo 2.43-2ubuntu2.8 ;; stonking) echo 2.44-1ubuntu2.2 ;;
    bookworm) echo 2.36-9+deb12u15 ;; trixie) echo 2.41-12+deb13u6 ;;
    *) echo unknown ;;
  esac; }

pull() { # A failed pull stops the lab: it must never be recorded as "this image doesn't exist".
  local t; for t in 1 2 3 4 5; do docker pull -q "$1" >/dev/null && break; [ $t = 5 ] && { echo "could not pull $1"; exit 1; }; sleep $((t*10)); done
  docker image inspect -f "$1 {{index .RepoDigests 0}} created {{.Created}}" "$1" >>"$OUT/images.txt"
  row "$1" digest "$(docker image inspect -f '{{index .RepoDigests 0}}' "$1" | cut -d@ -f2)"; }

# Runs inside each image. Prints: codename, libc6 as pulled, libc6 after one upgrade of libc6 only.
INNER='set -e
. /etc/os-release; echo "codename=$VERSION_CODENAME"
echo "as_pulled=$(dpkg-query -W -f="\${Version}" libc6)"
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq >/dev/null 2>&1
echo "candidate=$(apt-cache policy libc6 | awk "/Candidate:/ {print \$2}")"
apt-get install -y -qq --only-upgrade libc6 >/dev/null 2>&1
echo "after_upgrade=$(dpkg-query -W -f="\${Version}" libc6)"'

check() { # image
  local i=$1 o c fx v
  pull "$i"
  o=$(docker run --rm "$i" sh -c "$INNER")
  c=$(sed -n 's/^codename=//p' <<<"$o"); fx=$(fixed_for "$c")
  row "$i" codename "$c"; row "$i" fixed_libc6_by_maker "$fx"
  for k in as_pulled candidate after_upgrade; do
    v=$(sed -n "s/^$k=//p" <<<"$o"); row "$i" "libc6_$k" "$v"
    if [ "$fx" = unknown ]; then row "$i" "${k}_has_fix" unknown
    elif docker run --rm "$i" dpkg --compare-versions "$v" ge "$fx"; then row "$i" "${k}_has_fix" yes
    else row "$i" "${k}_has_fix" no; fi
  done; }

echo "== 0. The free GitHub runner itself"
. /etc/os-release
hv=$(dpkg-query -W -f='${Version}' libc6); hf=$(fixed_for "$VERSION_CODENAME")
row "runner $ID $VERSION_ID" codename "$VERSION_CODENAME"
row "runner $ID $VERSION_ID" libc6_installed "$hv"
row "runner $ID $VERSION_ID" installed_has_fix "$(dpkg --compare-versions "$hv" ge "$hf" && echo yes || echo no)"

echo "== 1. Official images, pulled now"
for i in ubuntu:22.04 ubuntu:24.04 ubuntu:26.04 ubuntu:26.10 debian:12 debian:13 debian:12-slim debian:13-slim \
         python:3.13-slim python:3.14-slim node:22-slim node:24-slim; do
  check "$i"
done
date -u +"end %FT%TZ"
