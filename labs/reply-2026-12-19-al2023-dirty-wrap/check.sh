#!/usr/bin/env bash
# Amazon Linux 2023 and CVE-2026-145930: does the fix show up, how do you confirm it, is there a live patch?
# Boots Amazon's own KVM image of the release BEFORE the fix, updates it the way the advisory says, reboots.
# Reads and updates only. There is no exploit code in here. Needs Docker, KVM and about 10 GB of disk.
set -uo pipefail
cd "$(dirname "$0")"; OUT=${OUT:-evidence/local}; mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd)
CVE=CVE-2026-145930; R=$OUT/results.tsv; : > "$R"; W=$(mktemp -d); exec > >(tee "$OUT/run.log") 2>&1
rec(){ printf '%s\t%s\n' "$1" "$2" | tee -a "$R"; }
UA="Mozilla/5.0 (showmerit lab, one read)"
date -u

echo "== 1. Amazon's own pages"
curl -sSL -m 90 -A "$UA" https://alas.aws.amazon.com/alas2023.html > "$W/alas.html"
curl -sSL -m 90 -A "$UA" "https://explore.alas.aws.amazon.com/$CVE.html" > "$W/cve.html"
python3 - "$W" "$CVE" <<'PY' > "$W/pages.tsv"
import html, re, sys
w, cve = sys.argv[1:]
t = open(f"{w}/alas.html", errors="replace").read()
rows = re.findall(r"(?is)<tr.*?</tr>", t)
print(f"advisories in the AL2023 list\t{len(rows)}")
clean = lambda r: re.sub(r"\s+", " ", html.unescape(re.sub(r"<[^>]+>", " ", r))).strip()
hit = [clean(r) for r in rows if cve in r]
print(f"AL2023 list rows that name the CVE\t{len(hit)}")
for h in hit: print(f"list row\t{h[:200]}")
lp = [clean(r) for r in rows if "LIVEPATCH" in r]
print(f"live patch advisories in the list\t{len(lp)}"); print(f"newest live patch advisory\t{lp[0][:200] if lp else 'none'}")
print(f"live patch advisories that name the CVE\t{sum('LIVEPATCH' in h for h in hit)}")
c = clean(open(f"{w}/cve.html", errors="replace").read())
print(f"CVE page\t{c.split('Affected Packages',1)[-1].split('CVSS Scores')[0].strip()[:900]}")
PY
while IFS=$'\t' read -r a b; do rec "$a" "$b"; done < "$W/pages.tsv"

echo "== 2. The image of the release before the fix"
docker pull -q amazonlinux:2023 >/dev/null
OLD=$(docker run --rm amazonlinux:2023 rpm -q --qf '%{version}' system-release); rec "release of the container image" "$OLD"
U=""; for n in 0 1 2 3 4; do f="https://cdn.amazonlinux.com/al2023/os-images/$OLD.$n/kvm/al2023-kvm-$OLD.$n-kernel-6.1-x86_64.xfs.gpt.qcow2"; [ "$(curl -s -o /dev/null -w '%{http_code}' -I "$f")" = 200 ] && U=$f && break; done
rec "KVM image" "${U:-not found}"; [ -n "$U" ] || exit 1
sudo apt-get -qq update >/dev/null; sudo apt-get -qq -y install qemu-system-x86 qemu-utils cloud-image-utils >/dev/null 2>&1
sudo chmod 666 /dev/kvm
curl -sS -o "$W/al.qcow2" "$U"; curl -sS "${U%/*}/SHA256SUMS" | awk '{print $1}' > "$W/sum"; rec "image matches Amazon's SHA256SUMS" "$([ "$(sha256sum "$W/al.qcow2" | cut -d' ' -f1)" = "$(head -1 "$W/sum")" ] && echo yes || echo no)"
ssh-keygen -q -t ed25519 -N '' -f "$W/k"
printf '#cloud-config\nusers:\n  - default\n  - name: lab\n    sudo: ALL=(ALL) NOPASSWD:ALL\n    ssh_authorized_keys: ["%s"]\n' "$(cat "$W/k.pub")" > "$W/ud"; printf 'instance-id: lab\nlocal-hostname: lab\n' > "$W/md"
cloud-localds "$W/seed.iso" "$W/ud" "$W/md"
qemu-system-x86_64 -enable-kvm -cpu host -m 4096 -smp 2 -display none -serial file:"$OUT/console.log" -drive file="$W/al.qcow2",if=virtio -drive file="$W/seed.iso",media=cdrom -netdev user,id=n,hostfwd=tcp::2222-:22 -device virtio-net-pci,netdev=n -daemonize
S(){ ssh -q -i "$W/k" -p 2222 -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=5 lab@127.0.0.1 "$@"; }
up(){ for _ in $(seq 60); do S true && return 0; sleep 4; done; echo "VM not reachable"; tail -40 "$OUT/console.log"; exit 1; }
adv(){ S "sudo dnf -q $1 updateinfo list $2 --cve $CVE 2>/dev/null" | awk '{print $1, $NF}' | sort -u | paste -sd';' | sed 's/^$/nothing/'; }
up

echo "== 3. Before the update"
rec "before: running kernel" "$(S uname -r)"
rec "before: plain dnf, advisory for the CVE" "$(adv '' '')"
rec "before: --releasever=latest, advisory for the CVE" "$(adv --releasever=latest '')"
rec "before: newest release offered" "$(S 'sudo dnf check-release-update 2>&1' | grep -oE '2023\.[0-9.]+' | sort -Vu | tail -1)"

echo "== 4. Is there a live patch? (on the old kernel, with live patching switched on)"
S 'sudo dnf install -y kpatch-dnf kpatch-runtime && sudo dnf kernel-livepatch -y auto && sudo systemctl enable --now kpatch.service' 2>&1 | tail -15
rec "live patching: plugin and service" "$(S 'rpm -q kpatch-dnf; systemctl is-active kpatch.service' | paste -sd' ')"
rec "live patching: packages installed" "$(S 'rpm -qa | grep kernel-livepatch | sort' | paste -sd' ')"
rec "live patching: all patches for this kernel" "$(S 'k=$(uname -r); k=${k%.amzn*}; sudo dnf -q --releasever=latest repoquery "kernel-livepatch-$k*" 2>/dev/null' | sort -u | paste -sd' ' | sed 's/^$/nothing/')"
rec "live patching: advisory for the CVE, latest" "$(adv --releasever=latest --all)"
S 'sudo dnf --releasever=latest updateinfo list --all 2>/dev/null | grep -i livepatch | tail -8'
rec "live patching: support window" "$(S 'sudo dnf kernel-livepatch support 2>&1' | tail -1)"
S 'sudo kpatch list' || true

echo "== 5. The command from Amazon's advisory"
A=$(S "sudo dnf -q --releasever=latest updateinfo list --cve $CVE 2>/dev/null" | awk '$NF ~ /^kernel-[0-9]/{print $1}' | sort -u | head -1); rec "advisory for this kernel" "${A:-none}"
CMD=$(curl -sSL -m 60 -A "$UA" "https://alas.aws.amazon.com/AL2023/$A.html" | sed 's/<[^>]*>//g' | grep -oE "dnf update --advisory [A-Z0-9-]+ --releasever [0-9.]+" | head -1); rec "command on its page" "${CMD:-none}"
S "sudo $CMD -y" 2>&1 | tail -25
rec "after update, no reboot: running kernel" "$(S uname -r)"
rec "after update, no reboot: installed kernels" "$(S 'rpm -q kernel' | paste -sd' ')"
rec "after update, no reboot: plain dnf, advisory still listed" "$(adv '' '')"
rec "after update, no reboot: latest, advisory still listed" "$(adv --releasever=latest '')"
rec "after update, no reboot: latest, listed as installed" "$(adv --releasever=latest --installed)"
rec "after update, no reboot: needs-restarting -r" "$(S 'sudo dnf needs-restarting -r 2>&1; echo "exit $?"' | paste -sd' ' | cut -c1-400)"

echo "== 6. After the reboot"
S 'sudo systemctl reboot' || true; sleep 15; up
rec "after reboot: running kernel" "$(S uname -r)"
rec "after reboot: latest, advisory still listed" "$(adv --releasever=latest '')"
rec "after reboot: latest, listed as installed" "$(adv --releasever=latest --installed)"
rec "after reboot: package changelog names the CVE" "$(S "rpm -q --changelog kernel-\$(uname -r) | grep -c $CVE")"
S 'rpm -q --changelog kernel-$(uname -r) | head -25'
rec "after reboot: live patches for the new kernel" "$(S 'sudo kpatch list' 2>&1 | paste -sd' ' | cut -c1-300)"
echo "== done"; sha256sum "$R"
