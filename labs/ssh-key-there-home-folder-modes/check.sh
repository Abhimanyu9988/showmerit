#!/usr/bin/env bash
# Error. Prompt. Proof. #1: "Permission denied (publickey)" with the right key in authorized_keys, because the home folder
# is writable by everyone (chmod 777). Ubuntu 24.04 container with a normal OpenSSH server, ssh to 127.0.0.1 inside it.
# Not a real cloud instance. $0. lab2.sh: the start, TEST 1 (ChatGPT's first command, ssh -vvv), the server log, and
# TEST 2 (its second answer, sudo chmod 755 /home/deploy). The pass test: start and TEST 1 refused, TEST 2 logs in.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
OUT=${OUT:-evidence/local}; case $OUT in /*) ;; *) OUT=$HERE/$OUT;; esac
mkdir -p "$OUT"; date -u +"start %F %T UTC" > "$OUT/when.txt"
docker pull -q ubuntu:24.04 > /dev/null; docker image inspect ubuntu:24.04 --format '{{index .RepoDigests 0}}' > "$OUT/image.txt"
docker run --rm -v "$HERE:/lab:ro" ubuntu:24.04 bash -c '
  export DEBIAN_FRONTEND=noninteractive; apt-get update -qq >/dev/null && apt-get install -y -qq openssh-server openssh-client sudo >/dev/null 2>&1
  mkdir -p /run/sshd /tmp/w; cd /tmp/w
  { . /etc/os-release; echo "$PRETTY_NAME"; ssh -V 2>&1; dpkg-query -W openssh-server; } > /tmp/versions.txt
  bash /lab/lab2.sh "sudo chmod 755 /home/deploy" > /tmp/film.txt 2>&1
  cat /tmp/versions.txt; echo =====; cat /tmp/film.txt' > "$OUT/raw.txt" 2>&1
sed -n '1,/^=====$/p' "$OUT/raw.txt" | sed '$d' > "$OUT/versions.txt"; sed '1,/^=====$/d' "$OUT/raw.txt" > "$OUT/film.txt"
F=$OUT/film.txt
a=$(grep -c "Permission denied (publickey)" "$F"); b=$(grep -c "bad ownership or modes for directory /home/deploy" "$F"); c=$(grep -c "^logged in as deploy" "$F")
{ echo "refused before the fix: $a (want 2: start and TEST 1)"; echo "server log names the home folder: $b"; echo "TEST 2 logged in: $c"
  [ "$a" = 2 ] && [ "$b" -ge 1 ] && [ "$c" = 1 ] && echo "VERDICT: PASS" || echo "VERDICT: FAIL"; } > "$OUT/verdict.txt"
date -u +"end %F %T UTC" >> "$OUT/when.txt"; cat "$OUT/verdict.txt"
