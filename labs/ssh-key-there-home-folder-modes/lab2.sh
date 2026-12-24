#!/bin/bash
# key is installed and good; home folder is writable by everyone. Test 1: ChatGPT's first command. Then read the server log. Test 2: its second answer ($1)
U=deploy; userdel -rf $U 2>/dev/null; useradd -m -s /bin/bash $U; usermod -p '*' $U
rm -f k k.pub sshd.log; ssh-keygen -q -t ed25519 -N '' -f k
install -d -m700 -o $U -g $U /home/$U/.ssh; install -m600 -o $U -g $U k.pub /home/$U/.ssh/authorized_keys
chmod 777 /home/$U
/usr/sbin/sshd -D -e -p 2222 -o PasswordAuthentication=no -o KbdInteractiveAuthentication=no -o PidFile=$PWD/pid 2>sshd.log & sleep 1
S="ssh $V -p 2222 -i k -o BatchMode=yes -o IdentitiesOnly=yes -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null"
echo "--- start"; $S -o LogLevel=ERROR $U@127.0.0.1 whoami 2>&1; echo "exit $?"
echo "--- TEST 1 ssh -vvv"; $S -vvv $U@127.0.0.1 whoami 2>&1 | grep -E "Offering public|we sent a publickey|Authentications that can|No more auth|Permission denied"
echo "--- server log"; grep -i refused sshd.log | sort -u
ls -ld /home/$U
[ -n "$1" ] && { echo "--- TEST 2 $1"; bash -c "$1"; $S -o LogLevel=ERROR $U@127.0.0.1 'echo logged in as $(whoami)' 2>&1; echo "exit $?"; ls -ld /home/$U; }
kill $(cat pid)
