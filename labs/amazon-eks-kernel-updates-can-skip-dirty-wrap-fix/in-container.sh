#!/bin/bash
# Runs inside one fresh amazonlinux container that stands in for a machine. $1 = locked | unlocked, $2 = plain | latest | advisory
# One command per container, so no step inherits what an earlier step changed.
set -u
lock=$1 step=$2
q() { rpm -q --qf '%{VERSION}-%{RELEASE}\n' kernel6.12 2>/dev/null | grep -E '^[0-9]' | sort -V | tail -1; }
ns="--setopt=tsflags=noscripts --setopt=install_weak_deps=False"
echo "RESULT repo_version=$(rpm -q --qf '%{VERSION}' system-release)"
echo "system-release: $(rpm -q system-release)"
dnf -y -q install python3-dnf-plugin-versionlock >/dev/null 2>/tmp/e || { cat /tmp/e; echo "LAB ERROR: versionlock plugin"; exit 1; }
# The last kernel6.12 build before the fix. Scriptlets are skipped: a container can't boot it.
dnf -y -q $ns install "kernel6.12-$START" >/dev/null 2>/tmp/e || { cat /tmp/e; echo "LAB ERROR: starting kernel"; exit 1; }
echo "RESULT start=$(q)"
[ "$lock" = locked ] && dnf -q versionlock 'kernel*' >/dev/null 2>&1   # the line in the EKS AL2023 image build
echo "RESULT kernel_locks=$(dnf -q versionlock list 2>/dev/null | grep -c '^kernel6.12-[0-9]')"
case $step in
  plain)    c="dnf -y upgrade" ;;
  latest)   c="dnf -y upgrade --releasever=latest" ;;
  advisory) c="dnf -y update --advisory $ADVISORY --releasever $ADVISORY_REL" ;;
esac
echo "\$ $c"
$c $ns > /tmp/out 2>&1; rc=$?
grep -E 'kernel6\.12|Nothing to do|Complete!|No security|No match|rror|releasever' /tmp/out | head -20 | sed 's/^/  /'
echo "RESULT exit=$rc"
echo "RESULT nothing_to_do=$(grep -c 'Nothing to do' /tmp/out)"
echo "RESULT end=$(q)"
