# Your SSH key is there. Access denied.

Error. Prompt. Proof. episode 1 (24 Dec 2026). `ssh` says `Permission denied (publickey).` although the right key is
in `~/.ssh/authorized_keys`. Cause in this lab: the user's home folder is writable by everyone (`chmod 777`), so OpenSSH
refuses the key. The client never says why; the server log does:
`Authentication refused: bad ownership or modes for directory /home/deploy`.

**Where:** an Ubuntu 24.04 container with a normal OpenSSH server, ssh to 127.0.0.1 inside it. Not a real cloud
instance. $0.

ChatGPT (temporary chats, "Medium"), asked the same two questions in two separate chats on 24 Dec 2026, answered the same:
first `ssh -vvv deploy@127.0.0.1` (shows the key is offered, then refused, but not why), then, given the server's log
line and `ls -ld`, `sudo chmod 755 /home/deploy`.

- `lab2.sh`: the setup, the start, TEST 1 (`ssh -vvv`), the server log, TEST 2 (`sudo chmod 755 /home/deploy`).
- `check.sh`: runs it in `ubuntu:24.04`; pass test: refused at the start and in TEST 1, logged in after TEST 2.

```
bash check.sh            # needs Docker; evidence in evidence/local
```

## Result, 24 Dec 2026: 2 of 2 PASS
claude-lab run 51555883270, two runners: https://github.com/Abhimanyu9988/Abhimanyu9988.github.io/actions/runs/51555883270
Both: refused at the start and in TEST 1 (`ssh -vvv` shows `Offering public key` and `we sent a publickey packet`,
then `Permission denied (publickey).`), server log `Authentication refused: bad ownership or modes for directory /home/deploy`,
`logged in as deploy` after `sudo chmod 755 /home/deploy`. Ubuntu 24.04.5 LTS, OpenSSH_9.6p1 Ubuntu-3ubuntu13.20
(`ubuntu@sha256:541f4bc68ba6...`). Evidence: `evidence/run1`, `evidence/run2`.

Not tested: other causes of the same error (wrong user, wrong key, `.ssh` or `authorized_keys` modes), a real cloud instance.
