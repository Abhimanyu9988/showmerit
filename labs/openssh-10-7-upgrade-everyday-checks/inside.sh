#!/usr/bin/env bash
# Runs inside the Debian 13 container as root. Builds both versions, starts one sshd of each on 127.0.0.1,
# then does the same everyday steps with each. Writes /out/results.tsv: check, 10.6p2, 10.7p1.
set -u
trap 'chmod -R a+rX /out' EXIT
L=/out/log.txt; : > $L; R=/out/results.tsv; V="10.6p2 10.7p1"
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq >>$L 2>&1; apt-get install -y -qq build-essential libssl-dev zlib1g-dev >>$L 2>&1
cat /etc/debian_version > /out/versions.txt; openssl version >> /out/versions.txt
useradd -r -d /var/empty -s /usr/sbin/nologin sshd 2>>$L; mkdir -p /var/empty; chmod 755 /var/empty
# '*' = no password but not locked: sshd built without PAM refuses a locked ('!') account, which is what useradd makes
useradd -m -s /bin/bash -p '*' lab; useradd -m -s /bin/bash -p '*' kg10.6p2; useradd -m -s /bin/bash -p '*' kg10.7p1; mkdir -p /home/lab/.ssh; chmod 700 /home/lab/.ssh
declare -A PORT=([10.6p2]=2206 [10.7p1]=2207) OTHER=([10.6p2]=10.7p1 [10.7p1]=10.6p2)
for v in $V; do
  tar xzf /lab/openssh-$v.tar.gz -C /tmp
  ( cd /tmp/openssh-$v && ./configure --prefix=/opt/$v --sysconfdir=/opt/$v/etc --with-privsep-path=/var/empty >>$L 2>&1 \
    && make -j"$(nproc)" >>$L 2>&1 && make install-nokeys >>$L 2>&1 ) || { echo "build of $v failed: run doesn't count" | tee -a $R; exit 1; }
  /opt/$v/bin/ssh -V >> /out/versions.txt 2>&1
done
c1() { tr -d '\r' | tr '\n\t' '  ' | sed -E 's/  +/ /g; s/^ //; s/ $//' | cut -c1-200; }
# one user key, the most common type today, made with 10.6
/opt/10.6p2/bin/ssh-keygen -q -t ed25519 -N "" -C lab -f /root/id_lab; cp /root/id_lab.pub /home/lab/.ssh/authorized_keys
chown -R lab /home/lab/.ssh; chmod 600 /home/lab/.ssh/authorized_keys
# servers: each version's own default host keys (ssh-keygen -A) and its shipped sshd_config
for v in $V; do
  /opt/$v/bin/ssh-keygen -A >>$L 2>&1
  # PerSourcePenalties off: every client here comes from 127.0.0.1, and keyscan's unauthenticated visits must not slow later steps
  { printf 'Port %s\nListenAddress 127.0.0.1\nPidFile /tmp/sshd-%s.pid\nPerSourcePenalties no\n' ${PORT[$v]} $v; cat /opt/$v/etc/sshd_config; } > /tmp/sshd-$v.conf
  /opt/$v/sbin/sshd -f /tmp/sshd-$v.conf -E /out/sshd-$v.log || echo "sshd $v did not start" >> $L
done
sleep 2
# client $1 to server $2, rest = ssh args
cl() { local c=$1 s=$2; shift 2; /opt/$c/bin/ssh -F /dev/null -i /root/id_lab -o IdentitiesOnly=yes -o BatchMode=yes \
  -o StrictHostKeyChecking=accept-new -o UserKnownHostsFile=/tmp/kh-$c-$s -p ${PORT[$s]} "$@"; }
kexl() { tr -d '\r' | grep -m1 "$1" | sed "s/.*$1 *//"; }
row() { printf '%s' "$1" >> $R; shift; for x in "$@"; do printf '\t%s' "$x" >> $R; done; printf '\n' >> $R; }
printf 'check\t10.6p2\t10.7p1\n' > $R

# 1. a new user key with no -t, as most guides say
a=(); for v in $V; do H=/home/kg$v; su kg$v -c "printf '\\n' | /opt/$v/bin/ssh-keygen -q -N ''" >>$L 2>&1
  f=$(ls $H/.ssh 2>/dev/null | grep -v '\.pub$' | tr '\n' ' '); t=$(/opt/$v/bin/ssh-keygen -l -f $H/.ssh/${f%% *}.pub 2>&1 | awk '{print $NF, $1}')
  a+=("file ${f% } , type $t"); done; row "ssh-keygen with no -t: new key" "${a[@]}"
# 2. host keys a fresh server gets
a=(); for v in $V; do a+=("$(ls /opt/$v/etc/ | grep '_key\.pub$' | sed 's/ssh_host_//; s/_key\.pub//' | tr '\n' ' ' | c1)"); done; row "ssh-keygen -A: host key types" "${a[@]}"
# 3-6. login, same version on both sides
a=(); b=(); d=(); e=(); for v in $V; do o=$(cl $v $v -v lab@127.0.0.1 echo login-ok 2>/tmp/v-$v); a+=("${o:-failed: $(tail -1 /tmp/v-$v | c1)}")
  b+=("$(kexl 'kex: algorithm:' < /tmp/v-$v)"); d+=("$(kexl 'kex: host key algorithm:' < /tmp/v-$v)")
  e+=("$(tr -d '\r' < /tmp/v-$v | grep -m1 'server->client cipher' | sed 's/.*cipher: //')"); done
row "login with an existing ed25519 key (same version both sides)" "${a[@]}"; row "key exchange chosen" "${b[@]}"; row "host key type chosen" "${d[@]}"; row "cipher, MAC, compression" "${e[@]}"
# 7-8. this version's client to the other version's server
a=(); b=(); for v in $V; do s=${OTHER[$v]}; o=$(cl $v $s -v lab@127.0.0.1 echo login-ok 2>/tmp/x-$v)
  a+=("to $s server: ${o:-failed: $(tail -1 /tmp/x-$v | c1)}"); b+=("$(kexl 'kex: algorithm:' < /tmp/x-$v) / $(kexl 'kex: host key algorithm:' < /tmp/x-$v)"); done
row "client of this version, server of the other" "${a[@]}"; row "  its key exchange / host key type" "${b[@]}"
# 9. compression asked for
a=(); for v in $V; do o=$(cl $v $v -C -v lab@127.0.0.1 echo login-ok 2>/tmp/c-$v); a+=("${o:-failed} , $(tr -d '\r' < /tmp/c-$v | grep -m1 'server->client cipher' | sed 's/.*compression: /compression: /')"); done
row "ssh -C (compression)" "${a[@]}"
# 10-12. files: sftp round trip, scp -r, sftp of a /proc file
head -c 1048576 /dev/urandom > /tmp/blob; mkdir -p /home/lab/d; echo a > /home/lab/d/a.txt; echo h > /home/lab/d/.hidden; chown -R lab /home/lab/d
a=(); b=(); d=(); e=(); for v in $V; do p=${PORT[$v]}; S="/opt/$v/bin/sftp -F /dev/null -i /root/id_lab -o IdentitiesOnly=yes -o BatchMode=yes -o StrictHostKeyChecking=accept-new -o UserKnownHostsFile=/tmp/kh-$v-$v -P $p"
  rm -f /tmp/back-$v; printf 'put /tmp/blob up-%s\nget up-%s /tmp/back-%s\n' $v $v $v | $S -b - lab@127.0.0.1 >/dev/null 2>/tmp/s-$v
  cmp -s /tmp/blob /tmp/back-$v && a+=("same 1 MiB file back") || a+=("failed: $(tail -1 /tmp/s-$v | c1)")
  rm -f /tmp/st-$v; echo "get /proc/self/status /tmp/st-$v" | $S -b - lab@127.0.0.1 >/dev/null 2>/tmp/p-$v
  [ -s /tmp/st-$v ] && b+=("read") || b+=("refused: $(grep -v '^sftp>' /tmp/p-$v | tail -1 | c1)")
  SC="/opt/$v/bin/scp -F /dev/null -i /root/id_lab -o IdentitiesOnly=yes -o BatchMode=yes -o StrictHostKeyChecking=accept-new -o UserKnownHostsFile=/tmp/kh-$v-$v -P $p"
  rm -rf /tmp/r-$v; mkdir /tmp/r-$v; $SC -r lab@127.0.0.1:d /tmp/r-$v/ 2>/tmp/q-$v; d+=("$(cd /tmp/r-$v/d 2>/dev/null && ls -A | tr '\n' ' ' | c1)")
  rm -rf /tmp/o-$v; mkdir /tmp/o-$v; $SC -O 'lab@127.0.0.1:d/*' /tmp/o-$v/ 2>/tmp/g-$v; e+=("got: $(ls -A /tmp/o-$v | tr '\n' ' ' | c1)$( [ -s /tmp/g-$v ] && echo " ($(tail -1 /tmp/g-$v | c1))")"); done
row "sftp: upload and download 1 MiB" "${a[@]}"; row "sftp: get /proc/self/status" "${b[@]}"
row "scp -r of a folder with a.txt and .hidden" "${d[@]}"; row "scp -O 'host:d/*' (legacy protocol)" "${e[@]}"
# 13-14. what the client now refuses
a=(); b=(); for v in $V; do o=$(/opt/$v/bin/ssh -F /dev/null -T -G 'web*' 2>&1 >/dev/null; echo "exit $?"); a+=("$(echo "$o" | c1)")
  o=$(/opt/$v/bin/ssh -F /dev/null -T -G -o 'KexAlgorithms=-*' lab@127.0.0.1 2>&1 >/dev/null; echo "exit $?"); b+=("$(echo "$o" | c1)"); done
row "ssh -G 'web*' (glob in host name)" "${a[@]}"; row "ssh -G -o KexAlgorithms=-* (removes every default)" "${b[@]}"
# 15-16. connection sharing: a master opened by 10.6 stays up through the upgrade
a=(); for v in $V; do a+=("$(/opt/$v/bin/ssh -F /dev/null -G -o 'ControlPath=/tmp/cm-%C' -p 2206 lab@127.0.0.1 | awk '/^controlpath/{print $2}')"); done
row "ControlPath /tmp/cm-%C, same host and user" "${a[@]}"
cl 10.6p2 10.6p2 -o ControlMaster=yes -o ControlPersist=120 -o 'ControlPath=/tmp/cm-%C' -fN lab@127.0.0.1 2>>$L; sleep 1
a=(); for v in $V; do o=$(/opt/$v/bin/ssh -F /dev/null -o 'ControlPath=/tmp/cm-%C' -p 2206 -O check lab@127.0.0.1 2>&1); a+=("$(echo "$o" | sed 's/(pid=[0-9]*)//' | c1)"); done
row "ssh -O check against a master opened by 10.6" "${a[@]}"
/opt/10.6p2/bin/ssh -F /dev/null -o 'ControlPath=/tmp/cm-%C' -p 2206 -O exit lab@127.0.0.1 >/dev/null 2>&1
# 17-19. algorithm lists and new options
for v in $V; do for q in kex key sig cipher mac; do /opt/$v/bin/ssh -Q $q > /out/Q-$q-$v.txt 2>&1; done; done
a=(); for v in $V; do a+=("kex $(wc -l < /out/Q-kex-$v.txt), key $(wc -l < /out/Q-key-$v.txt), sig $(wc -l < /out/Q-sig-$v.txt), cipher $(wc -l < /out/Q-cipher-$v.txt), mac $(wc -l < /out/Q-mac-$v.txt)"); done
row "ssh -Q: number of names" "${a[@]}"
{ for q in kex key sig cipher mac; do echo "== ssh -Q $q: only in 10.6p2"; comm -23 <(sort /out/Q-$q-10.6p2.txt) <(sort /out/Q-$q-10.7p1.txt)
  echo "== ssh -Q $q: only in 10.7p1"; comm -13 <(sort /out/Q-$q-10.6p2.txt) <(sort /out/Q-$q-10.7p1.txt); done; } > /out/query-diff.txt
a=(); for v in $V; do o=$(/opt/$v/bin/ssh-keyscan -O json -p 2207 127.0.0.1 2>&1 | head -c 400); a+=("$(echo "$o" | head -c 90 | c1)"); done
row "ssh-keyscan -O json (new option)" "${a[@]}"
a=(); for v in $V; do H=/home/kg$v; f=$(ls $H/.ssh | grep '\.pub$' | head -1); cat $H/.ssh/$f >> /home/lab/.ssh/authorized_keys
  o=$(/opt/$v/bin/ssh -F /dev/null -i $H/.ssh/${f%.pub} -o IdentitiesOnly=yes -o BatchMode=yes -o StrictHostKeyChecking=accept-new -o UserKnownHostsFile=/tmp/kh-$v-other -p ${PORT[${OTHER[$v]}]} lab@127.0.0.1 echo login-ok 2>&1); a+=("$(echo "$o" | c1)"); done
row "that new default key, login to the other version's server" "${a[@]}"
date -u +"inside done %F %T UTC" >> /out/versions.txt
