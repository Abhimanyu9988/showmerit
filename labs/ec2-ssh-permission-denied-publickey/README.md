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
