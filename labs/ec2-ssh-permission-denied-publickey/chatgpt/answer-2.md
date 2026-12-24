# ChatGPT, answer 2, word for word (the same prompt in a second new Temporary chat, a minute or so later)
Asked: 24 Dec 2026, between 08:58 and 09:00 UTC, chatgpt.com, a new Temporary chat, model picker showing "Medium". Prompt: prompt.txt.

The most likely cause is an incorrect SSH username.

Amazon Linux 2023 uses ec2-user as its default SSH username, whereas ubuntu is the default for Ubuntu EC2 instances.

Correct command:

```
ssh -i lab-key.pem ec2-user@lab-server
```

If your private key permissions are too permissive, also run:

```
chmod 400 lab-key.pem
```

The error indicates that your SSH client is reaching the server, but authentication is failing.

Assuming lab-key.pem corresponds to the instance's authorized key and the default username hasn't been customized, the corrected command should work.

No changes to security groups, firewall rules, SSH configuration, or password authentication are required.
