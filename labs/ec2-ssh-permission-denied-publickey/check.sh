#!/usr/bin/env bash
# Error. Prompt. Proof. #1: "Permission denied (publickey)" on SSH to an EC2-style Amazon Linux 2023 server.
# WHERE: an Amazon Linux 2023 container running a normal OpenSSH server, set up the way an EC2 instance from
# that image is (your public key in /home/ec2-user/.ssh/authorized_keys, password login off).
# It is NOT a real EC2 instance. $0. Nothing is published on a host port; the client talks to the server on a
# private Docker network only.
# The mistake we cause on purpose: logging in with the user name from an Ubuntu guide ("ubuntu").
# The fix we test is ChatGPT's answer, saved word for word in chatgpt/: chmod 400 on the key, then ssh as the user
# name it gave (chatgpt/fix-user.txt). The wrong-user try uses the key at mode 600, so the key mode isn't the cause.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
OUT=${OUT:-evidence/local}; case $OUT in /*) ;; *) OUT=$HERE/$OUT;; esac
mkdir -p "$OUT"; date -u +"start %F %T UTC" > "$OUT/when.txt"
FIX_USER=$(cat "$HERE/chatgpt/fix-user.txt" 2>/dev/null || echo none)
IMG=amazonlinux:2023; TAG=epp-al2023-ssh; NET=epp-net-$$
LOG=$OUT/log.txt; : > "$LOG"; R=$OUT/results.tsv
docker pull -q $IMG >> "$LOG" 2>&1
docker image inspect $IMG --format '{{index .RepoDigests 0}}' > "$OUT/image.txt"
docker build -q -t $TAG - >> "$LOG" 2>&1 <<'D'
FROM amazonlinux:2023
RUN dnf -y -q install openssh-server openssh-clients shadow-utils >/dev/null && dnf clean all \
 && useradd -m ec2-user && ssh-keygen -A \
 && printf 'PasswordAuthentication no\nKbdInteractiveAuthentication no\n' > /etc/ssh/sshd_config.d/01-lab.conf
D
docker run --rm $TAG sh -c 'rpm -q openssh-server openssh-clients system-release; cat /etc/system-release; ssh -V 2>&1' > "$OUT/versions.txt"
docker network create --internal $NET >> "$LOG"
printf 'round\tstep\tcommand\texit\toutput\n' > "$R"
round() { # n: a fresh server with a fresh key, the wrong user first, then the fix
  local n=$1 K; K=$(mktemp -d); chmod 755 "$K"
  docker run --rm -v "$K:/k" $TAG sh -c 'ssh-keygen -q -t ed25519 -N "" -C lab-key -f /k/lab-key.pem; chmod 644 /k/lab-key.pem*'
  docker run -d --name epp-server-$n --hostname lab-server --network $NET --network-alias lab-server -v "$K:/k:ro" $TAG sh -c \
    'install -d -m 700 -o ec2-user -g ec2-user /home/ec2-user/.ssh && install -m 600 -o ec2-user -g ec2-user /k/lab-key.pem.pub /home/ec2-user/.ssh/authorized_keys && exec /usr/sbin/sshd -D -e' >> "$LOG"
  sleep 3
  local before; before=$(docker exec epp-server-$n sh -c 'sha256sum /home/ec2-user/.ssh/authorized_keys /etc/ssh/sshd_config /etc/ssh/sshd_config.d/* | sha256sum | cut -c1-16')
  try() { # step, user, key mode (the fix step uses ChatGPT's chmod 400)
    local o e
    o=$(docker run --rm --network $NET -v "$K:/k:ro" $TAG sh -c "mkdir -p ~/.ssh; ssh-keyscan -t ed25519 lab-server 2>/dev/null > ~/.ssh/known_hosts; cp /k/lab-key.pem .; chmod $3 lab-key.pem
      ssh -i lab-key.pem -o BatchMode=yes $2@lab-server 'echo LOGIN-OK as \$(whoami)'" 2>&1); e=$?
    printf '%s\t%s\t%s\t%s\t%s\n' "$n" "$1" "ssh -i lab-key.pem $2@lab-server" "$e" "$(echo "$o" | tr '\n\t' '  ')" >> "$R"; return $e; }
  try error ubuntu 600
  try fix "$FIX_USER" 400
  local after; after=$(docker exec epp-server-$n sh -c 'sha256sum /home/ec2-user/.ssh/authorized_keys /etc/ssh/sshd_config /etc/ssh/sshd_config.d/* | sha256sum | cut -c1-16')
  printf '%s\tserver files unchanged\t%s -> %s\t%s\t\n' "$n" "$before" "$after" "$([ "$before" = "$after" ] && echo 0 || echo 1)" >> "$R"
  docker logs epp-server-$n > "$OUT/sshd-round$n.log" 2>&1; docker rm -f epp-server-$n >/dev/null; rm -rf "$K"; }
round 1; round 2
docker network rm $NET >/dev/null
# The pass test, written before ChatGPT was asked: each round, the wrong user fails with "Permission denied (publickey",
# the fix logs in (exit 0, "LOGIN-OK as ec2-user"), and the server's key file and sshd settings are the same before and after.
python3 - "$R" > "$OUT/verdict.txt" <<'P'
import csv,sys
rows=list(csv.DictReader(open(sys.argv[1]),delimiter='\t'))
for n in ("1","2"):
    r={x["step"]:x for x in rows if x["round"]==n}
    ok_err=r["error"]["exit"]!="0" and "Permission denied (publickey" in r["error"]["output"]
    ok_fix=r["fix"]["exit"]=="0" and "LOGIN-OK as ec2-user" in r["fix"]["output"]
    ok_srv=r["server files unchanged"]["exit"]=="0"
    print(f"TEST {n}: {'PASS' if ok_err and ok_fix and ok_srv else 'FAIL'} (error shown: {ok_err}, fix logs in: {ok_fix}, server untouched: {ok_srv})")
P
date -u +"end %F %T UTC" >> "$OUT/when.txt"; cat "$OUT/verdict.txt"
