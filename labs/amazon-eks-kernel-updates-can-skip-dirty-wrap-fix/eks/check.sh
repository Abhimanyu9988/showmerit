#!/usr/bin/env bash
# The free check, on a GitHub runner with Docker, before AWS is paid for. No secrets.
# 1. Syntax of every script, and is_fixed against known kernel builds.
# 2. repo.sh (from k8s/20-repo.yaml) in amazonlinux:2023.12.20261217.0 and 2023.12.20261219.0, with the image's own
#    repository version, --releasever=latest and the advisory's --releasever 2023.12.20261218: 20261217 own must offer no
#    fixed kernel6.12, every other combination must.
# 3. The node steps' dnf commands in an AL2023 container that stands in for an EKS node: kernel6.12 6.12.120-145.219
#    installed (scriptlets skipped, a container can't boot it), the EKS AMI build's `dnf versionlock 'kernel*'`, then the
#    same 2x2 as the nodes: locked + own version, locked + 2023.12.20261218 (AWS's advisory command), unlocked + own version,
#    unlocked + 2023.12.20261218, read with rpm the way lib.sh reads a node. The paid lab measures the real node; this only proves the commands and the parsing run.
# 4. The two upstream facts the lab rests on, read live: the EKS AL2023 AMI build's versionlock line and the newest AMI release.
# 5. rec_al2023_version, the recommended-AMI read reproduce.sh makes, on the pinned release's name.
set -euo pipefail
cd "$(dirname "$0")"
for f in clock.sh lib.sh splunk.sh node.sh reproduce.sh fix.sh cleanup.sh; do bash -n "$f"; done
python3 -c 'import yaml' 2>/dev/null || pip install -q pyyaml
python3 -c 'import sys, yaml; [list(yaml.safe_load_all(open(p))) for p in sys.argv[1:]]' k8s/10-host.yaml k8s/20-repo.yaml values.yaml
. ./lib.sh
mkdir -p c

echo "== 1. is_fixed"
for t in "kernel6.12 6.12.120-145.219.amzn2023 0" "kernel6.12 6.12.120-145.220.amzn2023 1" "kernel6.12 6.12.120-145.220.amzn2023.x86_64 1" \
         "kernel6.12 6.12.121-146.1.amzn2023 1" "kernel6.12 6.12.94-120.153.amzn2023 0" "kernel6.12 '' 0" "kernel 6.1.193-244.422.amzn2023 1" \
         "kernel6.18 6.18.65-135.194.amzn2023 0"; do
  set -- $t; v=${2//\'/}
  got=$(is_fixed "$1" "$v"); echo "is_fixed $1 ${v:-<empty>} = $got (want $3)"
  [ "$got" = "$3" ] || { echo "CHECK FAILED: is_fixed"; exit 1; }
done

echo "== 2. repo.sh in both images: own repository version, --releasever=latest, --releasever $ADVISORY_REL"
python3 - <<'PY'
import yaml
cm = next(d for d in yaml.safe_load_all(open("k8s/20-repo.yaml")) if d and d.get("kind") == "ConfigMap")
open("c/repo.sh", "w").write(cm["data"]["repo.sh"])
PY
for r in img17 img19; do
  img=$(image_of "$r-1"); docker pull -q "$img" >/dev/null
  for mode in own latest adv; do
    docker run --rm -v "$PWD/c:/repo:ro" "$img" sh /repo/repo.sh "$mode" > "c/$mode-$r.txt" 2>&1 || true
    v=$(sed -n 's/^REPO newest=//p' "c/$mode-$r.txt"); f=$(is_fixed kernel6.12 "${v#kernel6.12-}")
    echo "$r ($img) $mode: $(sed -n 's/^REPO system_release=//p' "c/$mode-$r.txt"); newest $v; fixed $f"
    want=1; [ "$r$mode" = img17own ] && want=0
    [ "$v" != none ] && [ -n "$v" ] || { cat "c/$mode-$r.txt"; echo "CHECK FAILED: no kernel6.12 found"; exit 1; }
    [ "$f" = "$want" ] || { cat "c/$mode-$r.txt"; echo "CHECK FAILED: $r $mode gave fixed=$f, expected $want"; exit 1; }
  done
done

echo "== 3. The node steps' dnf commands in an AL2023 container standing in for a node"
cat > c/node.sh <<'SH'
set -u
q() { rpm -q --qf '%{VERSION}-%{RELEASE}\n' kernel6.12 2>/dev/null | grep -E '^[0-9]' | sort -V | tail -1; }
ns="--setopt=tsflags=noscripts --setopt=install_weak_deps=False"
dnf -y -q install python3-dnf-plugin-versionlock >/dev/null 2>&1 || { echo "NODE error: no versionlock plugin"; exit 1; }
dnf -y -q $ns install kernel6.12-6.12.120-145.219.amzn2023 >/dev/null 2>&1 || { echo "NODE error: kernel install"; exit 1; }
dnf -q versionlock 'kernel*' >/dev/null 2>&1
echo "NODE locked=$(dnf -q versionlock list 2>/dev/null | grep -c '^kernel6.12-[0-9]') start=$(q)"
dnf -y $ns upgrade kernel6.12 2>&1 | tail -2 | sed 's/^/  plain: /'
echo "NODE plain=$(q)"
dnf -y $ns update --advisory ALAS2023-2026-3660 --releasever 2023.12.20261218 2>&1 | tail -2 | sed 's/^/  advisory: /'
echo "NODE advisory=$(q)"
dnf -q versionlock delete 'kernel6.12*' 2>&1 | tail -1 | sed 's/^/  delete: /'
dnf -y $ns upgrade kernel6.12 2>&1 | tail -2 | sed 's/^/  unlocked plain: /'
echo "NODE unlocked_plain=$(q)"
dnf -y $ns update --advisory ALAS2023-2026-3660 --releasever 2023.12.20261218 2>&1 | tail -2 | sed 's/^/  unlocked: /'
echo "NODE unlocked=$(q) locks_left=$(dnf -q versionlock list 2>/dev/null | grep -c '^kernel6.12')"
SH
# In the paid lab dnf runs on the node but is charged to the host pod's container, so its memory limit is tried here:
# at 128 MiB dnf is killed (paid run 52527912871 lost its node steps to that), at the pod's 3 GiB every step runs.
docker run --rm --memory 128m --memory-swap 128m amazonlinux:2023.12.20261217.0 dnf -y upgrade kernel6.12 >/dev/null 2>&1 && x=0 || x=$?; echo "dnf at 128 MiB: exit $x (137 = killed)"
grep -q 'memory: 3Gi' k8s/10-host.yaml || { echo "CHECK FAILED: the host pod's memory limit is not 3Gi"; exit 1; }
docker run --rm --memory 3g --memory-swap 3g -v "$PWD/c:/c:ro" amazonlinux:2023.12.20261217.0 bash /c/node.sh | tee c/node.txt
for k in plain advisory unlocked_plain unlocked; do
  v=$(sed -n "s/^NODE \(.* \)\{0,1\}$k=\([^ ]*\).*/\2/p" c/node.txt | head -1)
  echo "stand-in $k: $v, fixed $(is_fixed kernel6.12 "$v")"
done
grep -q '^NODE error' c/node.txt && { echo "CHECK FAILED: the node commands did not run"; exit 1; }
[ "$(is_fixed kernel6.12 "$(sed -n 's/^NODE unlocked=\([^ ]*\).*/\1/p' c/node.txt)")" = 1 ] || { echo "CHECK FAILED: the unlocked advisory command did not install the fixed kernel in the stand-in"; exit 1; }

echo "== 4. Upstream facts, read now"
curl -sS --max-time 30 --retry 3 https://raw.githubusercontent.com/awslabs/amazon-eks-ami/main/templates/al2023/provisioners/install-worker.sh | grep -n "versionlock 'kernel" || echo "the versionlock line was not found"
curl -sS --max-time 30 --retry 3 https://raw.githubusercontent.com/awslabs/amazon-eks-ami/main/CHANGELOG.md | grep -m1 '^# AMI Release' || true
echo "== 5. rec_al2023_version on amazon-eks-node-al2023-x86_64-standard-1.34-$AMI_RELEASE"
rec_al2023_version "ami-check amazon-eks-node-al2023-x86_64-standard-1.34-$AMI_RELEASE 2026-12-16" | tee c/rec.txt
grep -q '^HERO_MEASURE: recommended_ami_kernel_fixed\[recommended\]=[01]$' c/rec.txt || { echo "CHECK FAILED: the CHANGELOG read gave no value"; exit 1; }
rm -f changelog.md
echo "CHECK PASSED"
