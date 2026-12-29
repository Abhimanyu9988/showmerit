#!/usr/bin/env bash
# Error. Prompt. Proof. #4 (29 Dec 2026): "SSH just hangs", then "port 22: Connection timed out".
# Two Ubuntu 24.04 containers on one Docker network: a server at 10.20.0.10 with a normal OpenSSH server and ufw on
# (default deny incoming, no SSH rule), a client at 10.20.0.20, and a second client at 10.20.0.30.
# Not a real cloud instance: no EC2, no security group. $0.
# It runs Gemini's commands from two temporary chats (gemini-chat1.md, gemini-chat2.md) in order:
#   START   ssh from the client with no timeout option: how long it hangs, and the error
#   TEST 1  chat 1's first command  sudo ss -tlnp | grep ':22'       (is sshd listening?)
#   TEST 2  chat 1's second command (chat 2's first is the same kind) tcpdump during an ssh try: do SYNs arrive, does anything answer?
#   FIX     chat 1's third answer   sudo ufw allow in from 10.20.0.20 to any port 22 proto tcp   -> ssh logs in
#           the second client (10.20.0.30) still times out: the rule lets in one address only
#   FIX B   on a new server, chat 2's third answer  sudo ufw allow in on eth0 from 10.20.0.20 to any port 22 proto tcp
#   REFUSED for contrast: firewall open for the client, sshd stopped -> "Connection refused", at once
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
OUT=${OUT:-evidence/local}; case $OUT in /*) ;; *) OUT=$HERE/$OUT;; esac
mkdir -p "$OUT"; date -u +"start %F %T UTC" > "$OUT/when.txt"
K=$(mktemp -d); NET=sshlab$$
docker pull -q ubuntu:24.04 > /dev/null; docker image inspect ubuntu:24.04 --format '{{index .RepoDigests 0}}' > "$OUT/image.txt"
docker network create --subnet 10.20.0.0/24 $NET > /dev/null
cli() { docker run -d --name $1 --network $NET --ip $2 ubuntu:24.04 sleep infinity > /dev/null
        docker exec $1 bash -c 'export DEBIAN_FRONTEND=noninteractive; apt-get update -qq >/dev/null && apt-get install -y -qq openssh-client >/dev/null 2>&1; install -d -m 700 ~/.ssh'; }
srv() { docker run -d --name $1 --hostname web1 --network $NET --ip 10.20.0.10 --cap-add NET_ADMIN --cap-add NET_RAW -v "$K:/keys" -v "$HERE:/lab:ro" ubuntu:24.04 sleep infinity > /dev/null
        docker exec $1 bash /lab/server.sh; }
try() { # try <client> <extra ssh options>: one ssh, timed
  docker exec $1 bash -c "s=\$(date +%s%N); ssh $2 -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o BatchMode=yes deploy@10.20.0.10 'echo logged in as \$(whoami) on \$(hostname)'; r=\$?; e=\$(date +%s%N); awk -v r=\$r -v d=\$((e-s)) 'BEGIN{printf \"exit %d after %.1f s\\n\", r, d/1e9}'" 2>&1; }
cli c1 10.20.0.20; cli c2 10.20.0.30
docker exec c1 ssh-keygen -q -t ed25519 -N "" -f /root/.ssh/id_ed25519 -C lab   # one key for both clients
docker cp -q c1:/root/.ssh/id_ed25519 "$K/id_ed25519"; docker cp -q c1:/root/.ssh/id_ed25519.pub "$K/id_ed25519.pub"
docker cp -q "$K/id_ed25519" c2:/root/.ssh/id_ed25519; docker exec c2 chmod 600 /root/.ssh/id_ed25519
srv s1
docker exec c1 ssh -V > "$OUT/client-versions.txt" 2>&1; cp "$K/server-versions.txt" "$OUT/server-versions.txt"
F=$OUT/film.txt
{
echo "== START: ssh deploy@10.20.0.10 (no timeout option)"; try c1 ""
echo "== TEST 1: sudo ss -tlnp | grep ':22'"; docker exec s1 bash -c "sudo ss -tlnp | grep ':22'"
echo "== TEST 2: sudo tcpdump -ni any 'tcp port 22' (chat 2's first command; chat 1's tcpdump only filters SYNs) during one ssh try (15 s)"
docker exec -d s1 bash -c "timeout 18 sudo tcpdump -ni any 'tcp port 22' > /tmp/td.txt 2>/dev/null"; sleep 2
try c1 "-o ConnectTimeout=15" | sed "s/^/  (during tcpdump) /"; sleep 3
docker exec s1 bash -c "cat /tmp/td.txt"; echo "SYN in: $(docker exec s1 grep -c 'In .*Flags \[S\],' /tmp/td.txt)  SYN-ACK out: $(docker exec s1 grep -c 'Out .*Flags \[S\.\]' /tmp/td.txt)"
echo "== sudo ufw status verbose"; docker exec s1 sudo ufw status verbose
echo "== FIX: sudo ufw allow in from 10.20.0.20 to any port 22 proto tcp"; docker exec s1 sudo ufw allow in from 10.20.0.20 to any port 22 proto tcp
docker exec s1 sudo ufw status
echo "== AFTER, client 10.20.0.20"; try c1 ""
echo "== AFTER, other client 10.20.0.30 (15 s limit)"; try c2 "-o ConnectTimeout=15"
echo "== REFUSED: sshd stopped, firewall open for 10.20.0.20"; docker exec s1 pkill -x sshd; sleep 1; try c1 ""
} > "$F" 2>&1
docker rm -f s1 > /dev/null; srv s2
{
echo "== FIX B (new server): sudo ufw allow in on eth0 from 10.20.0.20 to any port 22 proto tcp"
docker exec s2 sudo ufw allow in on eth0 from 10.20.0.20 to any port 22 proto tcp; try c1 ""
} >> "$F" 2>&1
docker rm -f s2 c1 c2 > /dev/null; docker network rm $NET > /dev/null; rm -rf "$K"
cp "$HERE"/gemini-chat*.md "$OUT"/ 2>/dev/null
t=$(grep -A2 '^== START' "$F" | grep -o 'after [0-9.]* s'); 
a=$(grep -c 'port 22: Connection timed out' "$F"); b=$(grep -c '^LISTEN .*0.0.0.0:22 .*sshd' "$F"); c=$(grep -c '^logged in as deploy on web1' "$F"); d=$(grep -c 'port 22: Connection refused' "$F")
syn=$(grep -o 'SYN in: [0-9]*' "$F" | grep -o '[0-9]*$'); ack=$(grep -o 'SYN-ACK out: [0-9]*' "$F" | grep -o '[0-9]*$')
{ echo "START hung for: $t"; echo "timed out: $a (want 3: the start, the try during tcpdump, the other client after the fix)"; echo "sshd listening: $b (want 1)"
  echo "SYN in: $syn (want 1 or more)  SYN-ACK out: $ack (want 0)"; echo "logged in: $c (want 2: FIX and FIX B)"; echo "refused with sshd stopped: $d (want 1)"
  [ "$a" = 3 ] && [ "$b" = 1 ] && [ "${syn:-0}" -ge 1 ] && [ "$ack" = 0 ] && [ "$c" = 2 ] && [ "$d" = 1 ] && echo "VERDICT: PASS" || echo "VERDICT: FAIL"; } > "$OUT/verdict.txt"
date -u +"end %F %T UTC" >> "$OUT/when.txt"; cat "$OUT/verdict.txt"
