# SSH just hangs. What's blocking it?

Error. Prompt. Proof. episode 4 (29 Dec 2026). `ssh` hangs for about two minutes, then prints
`ssh: connect to host 10.20.0.10 port 22: Connection timed out`. Cause in this lab: the server's firewall, ufw, is on
with its usual default (deny incoming) and has no rule for SSH, so it drops the connection packets without an answer.
sshd itself is running.

**Where:** two Ubuntu 24.04 containers on one Docker network (server 10.20.0.10, client 10.20.0.20, a second client
10.20.0.30), normal OpenSSH server, ufw 0.36.2. Not a real cloud instance: no EC2 and no security group. $0.

Gemini (gemini.google.com, temporary chats, mode "Auto"), asked the same first question in two separate chats on
29 Dec 2026 (`gemini-chat1.md`, `gemini-chat2.md`):
- Chat 1: first `sudo ss -tlnp | grep ':22'` (is sshd listening?), then, asked for a fix, it said there was no single
  fix yet and gave `tcpdump` to see if the connection packets arrive; with that result and `ufw status verbose`, it gave
  `sudo ufw allow in from 10.20.0.20 to any port 22 proto tcp`.
- Chat 2: first `tcpdump`, then, asked for a fix, "There isn't a single safe one-command fix" and a check of ufw,
  nftables and ss; with that result it gave `sudo ufw allow in on eth0 from 10.20.0.20 to any port 22 proto tcp`
  (its second answer, before it saw the ufw output, had also listed `sudo ufw allow 22/tcp` for "ufw is active and doesn't allow 22/tcp"; after it, it named that one only for "any address").

- `server.sh`: the server: OpenSSH server, user `deploy`, ufw default deny incoming, on.
- `check.sh`: the start (one ssh with no timeout option, timed), TEST 1 (`ss`), TEST 2 (`tcpdump` during one ssh
  try), both fixes, the second client after the fix, and sshd stopped for contrast ("Connection refused").

```
bash check.sh            # needs Docker; evidence in evidence/local
```

## Result, 29 Dec 2026: 2 of 2 PASS
claude-lab run 52524737910, two runners: https://github.com/Abhimanyu9988/Abhimanyu9988.github.io/actions/runs/52524737910
Both: the first ssh hung 133.4 s and 134.3 s, then `ssh: connect to host 10.20.0.10 port 22: Connection timed out`.
TEST 1: `0.0.0.0:22` LISTEN by sshd. TEST 2: tcpdump saw the same SYN from 10.20.0.20 arrive 8 times in 15 s and
0 SYN-ACK leave. After `sudo ufw allow in from 10.20.0.20 to any port 22 proto tcp`: `logged in as deploy on web1` in
0.2 s; the second client, 10.20.0.30, still timed out (15 s limit). Chat 2's rule (`... in on eth0 from 10.20.0.20 ...`)
on a new server: logged in. With sshd stopped and the firewall open for the client: `Connection refused` in 0.0 s.
Ubuntu 24.04.5 LTS, OpenSSH_9.6p1 Ubuntu-3ubuntu13.20, ufw 0.36.2-6, tcpdump 4.99.4
(`ubuntu@sha256:541f4bc68ba6...`).

Not tested: a real cloud instance (EC2 security groups, network ACLs), nftables or iptables rules outside ufw, a wrong IP
or route, other AIs, Gemini's other modes.
