# Can this machine make the post-quantum SSH key GitLab.com takes?

GitLab.com takes `ssh-mldsa44-ed25519` keys since December 2026. This lab asks about 30 images three things: which OpenSSH do you have, can you
make that key, and can you log in with one that was made somewhere else (a CI deploy key)? The login goes to our own ssh server in a container.

`bash check.sh` needs Docker and about 15 minutes. No account is used and nothing logs in at GitLab or GitHub. All keys are thrown away.
