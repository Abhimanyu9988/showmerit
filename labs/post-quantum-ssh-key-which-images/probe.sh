#!/bin/sh
# Runs inside one image as root. /k holds throwaway keys made for this run by an OpenSSH 10.6 or newer image.
# Prints one tab separated row.
t() { printf '%s' "$1" | tr '\t\r\n' '   ' | sed 's/  */ /g;s/ *$//' | cut -c1-170; }
had=yes
if ! command -v ssh-keygen >/dev/null 2>&1 || ! command -v ssh >/dev/null 2>&1; then
  had="no, installed"
  { if command -v apt-get; then apt-get update -q; DEBIAN_FRONTEND=noninteractive apt-get install -yq --no-install-recommends openssh-client $APT_EXTRA
    elif command -v apk; then apk add --no-cache openssh-client openssh-keygen
    elif command -v microdnf; then microdnf install -y openssh openssh-clients
    elif command -v dnf; then dnf install -yq openssh openssh-clients
    elif command -v pacman; then pacman -Sy --noconfirm openssh
    fi; } >/tmp/inst 2>&1
fi
if [ -n "$BACKPORTS" ]; then
  had="from $BACKPORTS"
  echo "deb http://deb.debian.org/debian $BACKPORTS main" > /etc/apt/sources.list.d/bp.list
  { apt-get update -q; DEBIAN_FRONTEND=noninteractive apt-get install -yq --no-install-recommends -t "$BACKPORTS" openssh-client; } >/tmp/inst 2>&1
fi
os=$(. /etc/os-release 2>/dev/null; echo "$PRETTY_NAME")
v=$(ssh -V 2>&1 | head -1 | cut -d, -f1)
command -v ssh-keygen >/dev/null 2>&1 || { printf '%s\t%s\t%s\tno ssh-keygen\t-\t-\t-\t-\n' "$(t "$os")" "$had" "$(t "$v")"; exit 0; }
w=/tmp/w; mkdir -p $w; cd $w
o=$(ssh-keygen -q -t ed25519 -N '' -f old 2>&1); c="exit $?"; [ -z "$o" ] || c="$c: $o"
o=$(ssh-keygen -q -t mldsa44-ed25519 -N '' -f new 2>&1); m="exit $?"; [ -z "$o" ] || m="$m: $o"
n=-; [ -f new.pub ] && { n=$(cut -d' ' -f1 new.pub); [ -d /out ] && [ -n "$SAVE" ] && cp new new.pub /out/; }
# a key that was made on a newer machine, the way a CI deploy key is used
mkdir -p /root/.ssh; cp /k/good /k/ctl $w/; chmod 600 $w/good $w/ctl
S="-F /dev/null -o BatchMode=yes -o IdentitiesOnly=yes -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR -o ConnectTimeout=10"
o=$(ssh $S -i $w/good root@sshd echo ok 2>&1); g="exit $?: $(printf '%s' "$o" | grep -v 'post-quantum\|store now\|server may need' | head -3)"
o=$(ssh $S -i $w/ctl root@sshd echo ok 2>&1); e="exit $?: $(printf '%s' "$o" | grep -v 'post-quantum\|store now\|server may need' | head -3)"
printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$(t "$os")" "$had" "$(t "$v")" "$(t "$c")" "$(t "$m")" "$n" "$(t "$g")" "$(t "$e")"
