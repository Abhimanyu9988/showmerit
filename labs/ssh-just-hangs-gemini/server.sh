#!/usr/bin/env bash
# Inside the "server" container (Ubuntu 24.04): OpenSSH server, user deploy, and ufw on with its usual default
# (deny incoming) and no rule for SSH. That is the block we made on purpose.
set -u
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq >/dev/null && apt-get install -y -qq openssh-server ufw sudo tcpdump iproute2 >/dev/null 2>&1
mkdir -p /run/sshd && chmod 755 /run/sshd
useradd -m -s /bin/bash deploy
install -d -m 700 -o deploy -g deploy /home/deploy/.ssh
install -m 600 -o deploy -g deploy /keys/id_ed25519.pub /home/deploy/.ssh/authorized_keys
/usr/sbin/sshd
ufw default deny incoming >/dev/null; ufw --force enable >/dev/null
{ . /etc/os-release; echo "$PRETTY_NAME"; ssh -V 2>&1; dpkg-query -W openssh-server ufw tcpdump; } > /keys/server-versions.txt
