#!/usr/bin/env bash
# OpenSSH 10.7 came out on 28 Dec 2026. What changes for an everyday user who upgrades from 10.6?
# Both versions are built from the signed release tarballs on cdn.openbsd.org, in the same Debian 13 container,
# and talk only to each other on 127.0.0.1. Keys are made per run and thrown away. No account, no secret.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
OUT=${OUT:-evidence/local}; case $OUT in /*) ;; *) OUT=$HERE/$OUT;; esac
mkdir -p "$OUT"; date -u +"start %F %T UTC" > "$OUT/when.txt"
DL=$(mktemp -d); CDN=https://cdn.openbsd.org/pub/OpenBSD/OpenSSH
# pinned: sha256 of each tarball, and the release key's fingerprint (Damien Miller, OpenSSH release key)
declare -A SUM=([10.6p2]=9ae44872090cf2f06b3cf9ff147e7f16f309671340763ed2f99248398ae29d5b [10.7p1]=16f91007ae0b9730bafaa2d5f2ecf085e03e815d2c4283c325b4bfbb20d12460)
FPR=7168B983815A5EEF59A4ADFD2A3F414E736060BA
IMG=debian:13
curl -fsS -o "$DL/RELEASE_KEY.asc" $CDN/RELEASE_KEY.asc
export GNUPGHOME=$(mktemp -d); gpg -q --import "$DL/RELEASE_KEY.asc" 2>/dev/null
: > "$OUT/download.txt"
for v in 10.6p2 10.7p1; do
  curl -fsS -o "$DL/openssh-$v.tar.gz" $CDN/portable/openssh-$v.tar.gz
  curl -fsS -o "$DL/openssh-$v.tar.gz.asc" $CDN/portable/openssh-$v.tar.gz.asc
  got=$(sha256sum "$DL/openssh-$v.tar.gz" | cut -d' ' -f1)
  sig=$(gpg --status-fd 1 --verify "$DL/openssh-$v.tar.gz.asc" "$DL/openssh-$v.tar.gz" 2>/dev/null | awk '/VALIDSIG/{print $3}')
  echo "openssh-$v.tar.gz sha256 $got (pinned ${SUM[$v]}) signature key ${sig:-NONE} (pinned $FPR)" >> "$OUT/download.txt"
  [ "$got" = "${SUM[$v]}" ] && [ "$sig" = "$FPR" ] || { echo "checksum or signature mismatch for $v: run doesn't count" | tee -a "$OUT/download.txt"; exit 1; }
done
docker pull -q $IMG >/dev/null; echo "$IMG $(docker image inspect $IMG --format '{{index .RepoDigests 0}}')" > "$OUT/image.txt"
cp "$HERE/inside.sh" "$DL/"
docker run --rm --hostname lab -v "$DL:/lab:ro" -v "$OUT:/out" $IMG bash /lab/inside.sh
echo "exit $?" >> "$OUT/when.txt"; date -u +"end %F %T UTC" >> "$OUT/when.txt"
cat "$OUT/results.tsv"
