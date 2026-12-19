#!/usr/bin/env bash
# Which Linux versions and CI images can make, and use, the post-quantum SSH key GitLab.com takes since December 2026?
# No account, no login at GitLab or GitHub. All keys are throwaway keys made during the run.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
OUT=${OUT:-evidence/local}; case $OUT in /*) ;; *) OUT=$HERE/$OUT;; esac
mkdir -p "$OUT"; date -u +"start %F %T UTC" > "$OUT/when.txt"
K=$(mktemp -d); X=$(mktemp -d); chmod 755 "$K" "$X"
REF=debian:testing
docker network create pq >/dev/null

# 1. reference machine: newest OpenSSH, makes the two keys and runs a local ssh server that takes both
docker run -d --name sshd --hostname sshd --network pq -v "$K:/k" "$REF" sleep infinity >/dev/null
docker exec sshd sh -c 'apt-get update -q && DEBIAN_FRONTEND=noninteractive apt-get install -yq --no-install-recommends openssh-server openssh-client' > /tmp/ref.log 2>&1 || tail -5 /tmp/ref.log
docker exec sshd sh -c 'ssh-keygen -q -t mldsa44-ed25519 -N "" -C lab -f /k/good; ssh-keygen -q -t ed25519 -N "" -C lab -f /k/ctl; chmod 644 /k/*
  mkdir -p /root/.ssh /run/sshd; cat /k/good.pub /k/ctl.pub > /root/.ssh/authorized_keys; chmod 700 /root/.ssh; chmod 600 /root/.ssh/authorized_keys; /usr/sbin/sshd'
{ echo "image: $REF $(docker image inspect $REF --format '{{index .RepoDigests 0}}')"; docker exec sshd ssh -V 2>&1
  echo "public key starts with: $(cut -d' ' -f1 "$K/good.pub"), line length $(head -1 "$K/good.pub" | awk '{print length($1" "$2)}'); ed25519 line length $(awk '{print length($1" "$2)}' "$K/ctl.pub")"; } > "$OUT/reference.txt"
grep -q '^ssh-mldsa44-ed25519 ' "$K/good.pub" || echo "REFERENCE KEY HAS THE WRONG TYPE" >> "$OUT/reference.txt"

# 2. one row per image
R=$OUT/images.tsv; : > "$OUT/digests.tsv"
printf 'image\tsystem\tssh in the image\tversion\ted25519 key\tmldsa44-ed25519 key\tname in the .pub file\tlogin with a new key made elsewhere\tlogin with an ed25519 key\n' > "$R"
one() { # label image [docker args]
  local l=$1 i=$2; shift 2
  if ! docker pull -q "$i" >/dev/null 2>/tmp/pull; then printf '%s\tcould not pull: %s\n' "$l" "$(tr '\n\t' '  ' </tmp/pull | cut -c1-150)" >> "$R"; return; fi
  printf '%s\t%s\t%s\n' "$i" "$(docker image inspect "$i" --format '{{if .RepoDigests}}{{index .RepoDigests 0}}{{end}}')" "$(docker image inspect "$i" --format '{{.Created}}' | cut -c1-10)" >> "$OUT/digests.tsv"
  local r; r=$(timeout 240 docker run --rm --user 0 --network pq --entrypoint sh -v "$K:/k:ro" -v "$HERE/probe.sh:/probe.sh:ro" "$@" "$i" /probe.sh 2>/tmp/err | tail -1)
  printf '%s\t%s\n' "$l" "${r:-no result: $(tr '\n\t' '  ' </tmp/err | cut -c1-150)}" | tee -a "$R"
  [ "$i" = "$REF" ] || docker rmi -f "$i" >/dev/null 2>&1
}
for i in ubuntu:22.04 ubuntu:24.04 ubuntu:26.04 debian:12 debian:13; do one $i $i; done
one ubuntu:26.10 ubuntu:26.10 -v "$X:/out" -e SAVE=1
one "debian:13 + trixie-backports" debian:13 -e BACKPORTS=trixie-backports
for i in debian:testing fedora:44 fedora:45 almalinux:9 almalinux:10 amazonlinux:2023 alpine:3.23 alpine:latest alpine:edge archlinux:latest \
  alpine/git:latest docker:cli buildpack-deps:scm node:lts python:3 golang:latest cimg/base:current gitlab/gitlab-runner:latest gitlab/gitlab-runner:alpine \
  registry.gitlab.com/gitlab-org/gitlab-runner/gitlab-runner-helper:x86_64-latest jenkins/inbound-agent:latest hashicorp/terraform:latest \
  quay.io/argoproj/argocd:latest mcr.microsoft.com/devcontainers/base:ubuntu ghcr.io/renovatebot/renovate:latest \
  cimg/node:lts atlassian/default-image:latest jenkins/jenkins:lts; do one $i $i; done
one "node:lts + trixie-backports" node:lts -e BACKPORTS=trixie-backports
printf 'the GitHub runner itself (%s)\t%s\n' "${ImageOS:-unknown}" "$(ssh -V 2>&1 | cut -d, -f1)" > "$OUT/runner.txt"

# 3. the key Ubuntu 26.10 makes: does OpenSSH 10.6 take it?
{ if [ -f "$X/new.pub" ]; then
    echo "name in the file: $(cut -d' ' -f1 "$X/new.pub")"
    docker cp "$X/new.pub" sshd:/tmp/exp.pub >/dev/null; docker cp "$X/new" sshd:/tmp/exp >/dev/null
    docker exec sshd sh -c 'chown root /tmp/exp; chmod 600 /tmp/exp; echo "10.6, ssh-keygen -l on the public key:"; ssh-keygen -lf /tmp/exp.pub 2>&1; echo "exit $?"; echo "10.6, ssh-keygen -y on the private key:"; ssh-keygen -y -f /tmp/exp 2>&1 | cut -c1-120; cat /tmp/exp.pub >> /root/.ssh/authorized_keys'
    docker pull -q ubuntu:26.10 >/dev/null 2>&1
    echo "login from Ubuntu 26.10 with that key to a 10.6 server:"
    docker run --rm --network pq -v "$X:/x:ro" ubuntu:26.10 sh -c 'apt-get update -q >/dev/null 2>&1; apt-get install -yq --no-install-recommends openssh-client >/dev/null 2>&1; cp /x/new /tmp/n; chown root /tmp/n; chmod 600 /tmp/n; ssh -F /dev/null -i /tmp/n -o BatchMode=yes -o IdentitiesOnly=yes -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR root@sshd echo ok; echo "exit $?"' 2>&1
  else echo "no key was made on Ubuntu 26.10"; fi; } > "$OUT/ubuntu-26-10-key.txt"

# 4. signing, as git does it for commits: new client signs, older client checks
docker exec sshd sh -c 'cd /k; echo hello > msg; cp good /root/sk; cp good.pub /root/sk.pub; chmod 600 /root/sk; ssh-keygen -q -Y sign -f /root/sk -n git msg; echo "lab $(cat good.pub)" > signers; chmod 644 *' >/dev/null 2>&1
{ for i in debian:testing debian:13 ubuntu:24.04; do echo "## $i"; docker run --rm -v "$K:/k:ro" "$i" sh -c 'apt-get update -q >/dev/null 2>&1; apt-get install -yq --no-install-recommends openssh-client >/dev/null 2>&1; ssh-keygen -Y verify -f /k/signers -I lab -n git -s /k/msg.sig < /k/msg 2>&1 | sed "s/SHA256:.*/SHA256:(differs per run)/"'; done; } > "$OUT/signing.txt"

# 5. reading only: which host keys and which key types do the two sites name? No user key is offered, nobody logs in.
docker exec sshd sh -c 'for h in gitlab.com github.com; do echo "## $h"; ssh-keyscan -T 15 $h 2>/dev/null | ssh-keygen -lf - | sort
  for t in mldsa44-ed25519 ssh-mldsa44-ed25519; do echo "ssh-keyscan -t $t: $(ssh-keyscan -T 15 -t $t $h 2>&1 | grep -v "^#" | cut -c1-90 | head -2 | tr "\n" " ")"; done
  ssh -vv -F /dev/null -o BatchMode=yes -o PreferredAuthentications=none -o PubkeyAuthentication=no -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null git@$h 2>&1 | tr -d "\r" | grep -E "server-sig-algs|kex: algorithm|remote software" ; done' > "$OUT/sites.txt" 2>&1
docker rm -f sshd >/dev/null 2>&1; docker network rm pq >/dev/null 2>&1; rm -rf "$K" "$X" 2>/dev/null || sudo rm -rf "$K" "$X"
cd "$OUT"; sha256sum images.tsv ubuntu-26-10-key.txt signing.txt sites.txt > hashes.txt; date -u +"end %F %T UTC" >> when.txt
[ "$(wc -l < images.tsv)" -gt 25 ]
