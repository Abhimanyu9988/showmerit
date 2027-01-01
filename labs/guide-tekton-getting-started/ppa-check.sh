#!/usr/bin/env bash
# [ours, not a guide step] Is the CLI page's PPA block (Linux tab, "If you are using the latest releases of Ubuntu or
# Debian, you may use the TektonCD CLI PPA instead") stopped by our runner (Ubuntu 26.04, sudo-rs, no /root/.gnupg)
# or by the block itself? Runs the same block in clean Ubuntu 24.04 and 26.04 containers, then two changed versions
# of it, each in its own fresh container:
#   as-written  the page's 5 lines exactly (apt-get install of sudo, gnupg and ca-certificates first: a bare image
#               has none of them)
#   mkdir       the same 5 lines after `mkdir -m 700 -p /root/.gnupg` (a fresh root has no gpg home, and this gpg
#               call doesn't make one)
#   plain+own   the gpg home made, the key saved the way apt reads it (gpg --export into a plain keyring file), and
#               the release's own codename in place of "eoan" (the PPA serves noble, not resolute)
# Writes $OUT/ppa-check.txt. Uses $1 = file with the page's block.
set -uo pipefail
BLOCK=$1; OUT=${OUT:?}; R="$OUT/ppa-check.txt"; : > "$R"
PRE='export DEBIAN_FRONTEND=noninteractive; apt-get update -qq >/dev/null && apt-get install -y -qq sudo gnupg ca-certificates curl >/dev/null 2>&1'
# the key from the same keyserver, exported as a plain binary keyring (what apt's signed-by reads)
KEYFIX='sudo mkdir -m 700 -p /root/.gnupg && sudo mkdir -p /etc/apt/keyrings/ && sudo gpg --batch --no-default-keyring --keyring /tmp/k.kbx --keyserver keyserver.ubuntu.com --recv-keys 3EFE0E0A2F2F60AA && sudo gpg --batch --no-default-keyring --keyring /tmp/k.kbx --export 3EFE0E0A2F2F60AA | sudo tee /etc/apt/keyrings/tektoncd.gpg >/dev/null'
LAST='sudo apt update && sudo apt install -y tektoncd-cli'
one() { # image label script
  echo "=== $1 / $2" | tee -a "$R"
  timeout 420 docker run --rm -e BLOCK="$(cat "$BLOCK")" "$1" bash -c "$PRE; . /etc/os-release; echo \"image: \$PRETTY_NAME (\$VERSION_CODENAME)\"; $3; rc=\$?; echo \"[exit \$rc]\"; echo \"tkn: \$(command -v tkn || echo none) \$(tkn version 2>&1 | head -1)\"; dpkg -s tektoncd-cli 2>/dev/null | grep -E '^Version' || true" 2>&1 \
    | grep -vE '^(Get|Hit|Ign):|^$|stable CLI|^Reading|^Building|^Fetched|^Selecting|^Preparing|^Unpacking' | tail -25 | tee -a "$R"
}
for img in ubuntu:24.04 ubuntu:26.04; do
  one $img as-written 'bash -c "$BLOCK"'
  one $img mkdir 'sudo mkdir -m 700 -p /root/.gnupg && bash -c "$BLOCK"'
  one $img plain+own "$KEYFIX && echo \"deb [signed-by=/etc/apt/keyrings/tektoncd.gpg] http://ppa.launchpad.net/tektoncd/cli/ubuntu \$VERSION_CODENAME main\" | sudo tee /etc/apt/sources.list.d/tektoncd-ubuntu-cli.list && $LAST"
done
