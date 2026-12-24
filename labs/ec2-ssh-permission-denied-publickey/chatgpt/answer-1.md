# ChatGPT, answer 1, word for word
Asked: 24 Dec 2026, between 08:58 and 09:00 UTC, chatgpt.com, a new Temporary chat ("will ignore memory, plugins, and custom
instructions"), model picker showing "Medium". The prompt: prompt.txt, the error lines from our probe run
(evidence of claude-lab run 51550389339, same text in both runners).

The most likely cause is that you're using the wrong SSH username.

Amazon Linux 2023 uses ec2-user as its default username, whereas Ubuntu uses ubuntu.

Exact command to fix it:

```
ssh -i lab-key.pem ec2-user@lab-server
```

If your private key has overly permissive file permissions, also run:

```
chmod 400 lab-key.pem
```

The error indicates that your SSH client is reaching the SSH server, but authentication is failing.

Assuming lab-key.pem is the correct private key and the instance uses the default username, changing the username should resolve the issue.

No security group changes, firewall changes, or password authentication are needed.
