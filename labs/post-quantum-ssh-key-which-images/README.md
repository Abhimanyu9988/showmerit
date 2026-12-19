# Can this machine make and use the post-quantum SSH key GitLab.com takes?

GitLab.com takes `ssh-mldsa44-ed25519` keys since December 2026. This lab asks 35 images (Linux systems and images people use in CI): which OpenSSH
do you have, can you make that key, and can you log in with one made somewhere else, like a CI deploy key? The login goes to our own ssh
server in a container. An ordinary ed25519 key is the control.

Run of 19 December 2026, two machines, every table the same: https://github.com/Abhimanyu9988/showmerit/actions/runs/50509074101

| Came with ssh in the image | OpenSSH | New key |
|---|---|---|
| docker:cli, alpine/git, gitlab/gitlab-runner:alpine | 10.6 | works |
| hashicorp/terraform | 10.3 | no |
| argocd, devcontainers/base:ubuntu | 10.2 | no |
| node:lts, python:3, golang, buildpack-deps:scm, jenkins/jenkins:lts, jenkins/inbound-agent | 10.0 | no |
| gitlab/gitlab-runner:latest, cimg/base:current, cimg/node:lts, renovate | 9.6 | no |

| Linux, its own ssh package | OpenSSH | New key |
|---|---|---|
| Fedora 45, Alpine 3.25, Arch, Debian testing, Debian 13 with trixie-backports | 10.6 | works |
| Ubuntu 26.10 | 10.5 | makes a key under the old test name; OpenSSH 10.6 refuses it |
| Ubuntu 26.04, 24.04, 22.04, Debian 13, 12, Fedora 44, Alpine 3.23, AlmaLinux 10, 9, Amazon Linux 2023 | 8.9 to 10.2 | no |

Making the key on an older version says `unknown key type mldsa44-ed25519`. Using one made elsewhere says
`Load key "...": unknown or unsupported key type`, then `Permission denied (publickey)`. An ed25519 key worked on every row but one.

A signature made with the new key (the way git signs commits) can't be checked by OpenSSH 10.0 or 9.6 either.

On the two sites, only read, nobody logged in: gitlab.com names `ssh-mldsa44-ed25519` among the key types it takes and has a host key of that
type. github.com names neither.

Not counted: `atlassian/default-image:latest` (that tag is from 2017) and, in the first run, `bitnami/git` (even the ed25519 control failed
there, so it says nothing). Not tested: a real login at GitLab, macOS, Windows, ARM, programs with their own SSH code.
The images have a date, so run it again before relying on a row: `bash check.sh`, Docker, about 8 minutes. All keys are thrown away.
