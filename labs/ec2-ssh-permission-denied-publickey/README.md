# Permission denied (publickey) on EC2 SSH: one error, one ChatGPT prompt, two tests

Error. Prompt. Proof. episode 1 (24 Dec 2026).

**Where this was tested:** an Amazon Linux 2023 container (`amazonlinux:2023`) running a normal OpenSSH server,
set up the way an EC2 instance from that image is: your public key in `/home/ec2-user/.ssh/authorized_keys`,
password login off. It is **not** a real EC2 instance. Nothing is published on a host port: client and server
talk on a private Docker network. Cost: $0.

**The mistake, caused on purpose:** logging in as `ubuntu` (the user name in Ubuntu guides) on an Amazon Linux server.

## The pass test (written before ChatGPT was asked)
In each of two rounds, each with a fresh server and a fresh key:
1. the wrong user fails with `Permission denied (publickey`;
2. the fix logs in: `ssh` exits 0 and the server answers `LOGIN-OK as ec2-user`;
3. the server's `authorized_keys` and sshd settings are the same before and after (no "fix" that changes the server,
   turns password login on or opens anything).

## Run it
Needs Docker and internet for `dnf`.

```
bash check.sh            # evidence in evidence/local
```

`chatgpt/` holds the prompt and ChatGPT's answer word for word, and `chatgpt/fix-user.txt` the user name it told us to use.

## What happened (24 Dec 2026, claude-lab run 51550923715, two runners)
https://github.com/Abhimanyu9988/Abhimanyu9988.github.io/actions/runs/51550923715

ChatGPT, asked twice in new temporary chats (`chatgpt/answer-1.md`, `chatgpt/answer-2.md`), said the same both times:
wrong user name, Amazon Linux 2023 uses `ec2-user`, run `ssh -i lab-key.pem ec2-user@lab-server`, and `chmod 400`
the key if its permissions are too open. We ran exactly that.

| | runner 1 | runner 2 |
|---|---|---|
| TEST 1: `ubuntu` refused, ChatGPT's fix logs in, server untouched | PASS | PASS |
| TEST 2: the same on a fresh server with a fresh key | PASS | PASS |

The client only ever says `ubuntu@lab-server: Permission denied (publickey,gssapi-keyex,gssapi-with-mic).`
The server's own log says why: `Invalid user ubuntu`. Then `Accepted publickey for ec2-user`.

Versions: `amazonlinux:2023` (`sha256:420626b3a88d...`), Amazon Linux release 2023.12.20261217, OpenSSH 9.9p1
(openssh-server 9.9p1-16.amzn2023.0.1). Evidence: `evidence/run1`, `evidence/run2`.

AWS's own table of default user names (Amazon Linux: `ec2-user`, Ubuntu: `ubuntu`):
https://docs.aws.amazon.com/AWSEC2/latest/UserGuide/TroubleshootingInstancesConnecting.html

Not tested: a real EC2 instance, a wrong or lost key, a key with open permissions, other AMIs, other models.
