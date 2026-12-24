#!/usr/bin/env bash
# Dirty Wrap (CVE-2026-145930): which Linux systems that run Kubernetes nodes have a kernel with the fix TODAY?
# Asks the package repositories and the makers' own pages. Reads only: nothing is installed on this machine, no exploit code.
set -uo pipefail
cd "$(dirname "$0")"
CVE=CVE-2026-145930
OUT="$PWD/evidence/$(basename "${OUT:-local}")"; mkdir -p "$OUT"; R="$OUT/results.tsv"; : > "$R"; exec > >(tee "$OUT/run.log") 2>&1
rec(){ printf '%s\t%s\t%s\n' "$1" "$2" "$3" | tee -a "$R"; }
get(){ curl -sSL -m 60 --retry 2 -A "Mozilla/5.0 (showmerit lab, one read)" -w '%{http_code}' -o "$2" "$1" 2>/dev/null; }
text(){ python3 -c "import re,sys,html; t=open(sys.argv[1],errors='replace').read(); t=re.sub(r'(?is)<(script|style).*?</\1>',' ',t); print(re.sub(r'\s+',' ',html.unescape(re.sub(r'<[^>]+>',' ',t))))" "$1"; }
W=$(mktemp -d); date -u; uname -r

echo "== 1. Ubuntu: what its own CVE page says, and the newest kernel apt offers"
c=$(get "https://ubuntu.com/security/cves/$CVE.json" "$W/u.json"); echo "ubuntu json: $c"
python3 - "$W/u.json" <<'PY' | while IFS=$'\t' read -r a b c; do rec "$a" "$b" "$c"; done
import json, sys
try: d = json.load(open(sys.argv[1]))
except Exception as e: print(f"ubuntu\tCVE page\tnot readable: {type(e).__name__}"); sys.exit()
print(f"ubuntu\tpage updated\t{d.get('updated_at')}")
for p in d.get("packages", []):
    if p["name"] in ("linux", "linux-aws", "linux-azure", "linux-gcp", "linux-gke"):
        for s in p["statuses"]:
            if s["release_codename"] in ("jammy", "noble", "resolute"):
                print(f"ubuntu {s['release_codename']}\t{p['name']}\t{s['status']} {s.get('description') or ''}".rstrip())
PY
for v in 22.04 24.04 26.04; do
  docker run --rm ubuntu:$v bash -c 'apt-get update -qq >/dev/null 2>&1; for p in linux-image-generic linux-image-aws linux-image-azure linux-image-gcp; do echo "$p $(apt-cache policy $p | awk "/Candidate/{print \$2}")"; done' |
  while read -r p c; do rec "ubuntu $v" "newest $p" "$c"; done; done

echo "== 2. Debian: newest kernel, and is it at least the fixed one"
for x in "12 6.1.195-1" "13 6.12.122-1"; do set -- $x
  rec "debian $1" "newest linux-image-amd64" "$(docker run --rm debian:$1 bash -c "apt-get update -qq >/dev/null 2>&1; v=\$(apt-cache policy linux-image-amd64 | awk '/Candidate/{print \$2}'); dpkg --compare-versions \"\$v\" ge $2 && echo \"\$v fixed\" || echo \"\$v not fixed\"")"; done

echo "== 3. RPM systems: newest kernel, and does its changelog or an advisory name the CVE"
for i in almalinux:8 almalinux:9 almalinux:10 rockylinux/rockylinux:8 rockylinux/rockylinux:9 rockylinux/rockylinux:10 amazonlinux:2023; do
  docker run --rm -e CVE=$CVE $i bash -c '
    dnf -q -y install dnf-plugins-core >/dev/null 2>&1; p=kernel-core; [ -n "$(dnf -q repoquery --latest-limit=1 $p 2>/dev/null)" ] || p=kernel
    echo "newest $p|$(dnf -q repoquery --latest-limit=1 --qf "%{version}-%{release}" $p 2>/dev/null | tail -1)"
    n=$(dnf -q repoquery --latest-limit=1 --changelogs $p 2>/dev/null | tee /tmp/c | grep -c "$CVE"); echo "changelog lines read|$(wc -l </tmp/c)"; echo "changelog names the CVE|$([ "$n" -gt 0 ] && echo yes || echo no)"
    echo "advisory for the CVE|$(dnf -q updateinfo list --all --cve "$CVE" 2>/dev/null | awk "{print \$1}" | sort -u | paste -sd, | sed "s/^$/none/")"
    for k in kernel6.12 kernel6.18; do x=$(dnf -q repoquery --latest-limit=1 --qf "%{version}-%{release}" $k 2>/dev/null | tail -1); [ -n "$x" ] && echo "newest $k|$x"; done; true' 2>/dev/null |
  while IFS='|' read -r a b; do rec "$i" "$a" "$b"; done; done

docker run --rm -e CVE=$CVE amazonlinux:2023 bash -c '
  D="dnf -q --releasever=latest"; $D -y install dnf-plugins-core >/dev/null 2>&1
  for k in kernel kernel6.12 kernel6.18; do
    echo "latest release: newest $k|$($D repoquery --latest-limit=1 --qf "%{version}-%{release}" $k 2>/dev/null | tail -1)"
    echo "latest release: $k changelog names the CVE|$($D repoquery --latest-limit=1 --changelogs $k 2>/dev/null | grep -q "$CVE" && echo yes || echo no)"; done
  $D updateinfo list --all --cve "$CVE" 2>/dev/null | awk "{print \$1, \$3}" | grep -E " kernel(6\.[0-9]+)?-[0-9]" | sort -u | while read -r i k; do echo "latest release: advisory $i|$k"; done' 2>/dev/null |
while IFS='|' read -r a b; do rec "amazonlinux:2023" "$a" "$b"; done

echo "== 4. Ready-made node images"
gha(){ curl -sS -m 60 -H "Authorization: Bearer ${GH_TOKEN:-}" -H "Accept: application/vnd.github+json" "https://api.github.com/$1"; }
gha "repos/awslabs/amazon-eks-ami/releases?per_page=2" > "$W/eks.json"; gha "repos/bottlerocket-os/bottlerocket/releases?per_page=2" > "$W/br.json"; gha "repos/siderolabs/talos/releases?per_page=8" > "$W/talos.json"
python3 - "$W" "$CVE" <<'PY' | while IFS=$'\t' read -r a b c; do rec "$a" "$b" "$c"; done
import json, re, sys
w, cve = sys.argv[1:]
for n, f in (("EKS AMI", "eks"), ("Bottlerocket", "br"), ("Talos", "talos")):
    try: rel = json.load(open(f"{w}/{f}.json")); rel[0]["tag_name"]
    except Exception as e: print(f"{n}\trelease\tnot readable: {type(e).__name__}"); continue
    for r in rel:
        b = r["body"] or ""
        k = sorted(set(re.findall(r"(?i)(?:linux|kernel)[^\n|]{0,40}?\|?[^\n]{0,30}?\b([4-7]\.\d{1,2}\.\d{1,3}[-\w.]*)", b)))
        if n == "Talos":
            m = re.search(r"(?m)^Linux: ([\d.]+)", b); print(f"Talos\t{r['tag_name']} ({r['published_at'][:10]})\tLinux {m.group(1) if m else 'not named'}"); continue
        print(f"{n}\t{r['tag_name']} ({r['published_at'][:10]})\tkernels named: {', '.join(k[:12]) or 'none'}; names the CVE: {'yes' if cve in b else 'no'}")
PY
python3 - "$W/talos.json" "$W/eks.json" "$W/br.json" <<'PY'
import json, sys
for f in sys.argv[2:]:
    r = json.load(open(f))[0]; print("--", r["tag_name"], r["html_url"]); print(r["body"][:3500])
for r in json.load(open(sys.argv[1])):
    if r["tag_name"] in ("v1.14.8", "v1.13.14"): print("--", r["tag_name"]); print("\n".join(l[:200] for l in r["body"].splitlines() if "inux" in l or "ernel" in l))
PY
for ch in stable lts; do c=$(get "https://$ch.release.flatcar-linux.net/amd64-usr/current/flatcar_production_image_packages.txt" "$W/f"); rec "Flatcar $ch" "kernel in the current image" "$c $(grep -o 'sys-kernel/coreos-kernel-[0-9.]*' "$W/f" | head -1)"; done

echo "== 5. The cloud makers' own pages"
gha "repos/Azure/AKS/issues/6171" > "$W/aks.json"
python3 - "$W/aks.json" <<'PY' | while IFS=$'\t' read -r a b c; do rec "$a" "$b" "$c"; done
import json, re, sys
d = json.load(open(sys.argv[1])); b = d.get("body") or ""
print(f"AKS\tnotice last changed\t{d.get('updated_at')}")
print(f"AKS\tsays 'no node image has the kernel fix yet'\t{'yes' if 'no node image has the kernel fix yet' in b else 'no'}")
print(f"AKS\t'To be announced' in the table\t{len(re.findall('To be announced', b))}")
PY
python3 -c "import json,sys; print((json.load(open(sys.argv[1])).get('body') or '')[:6000])" "$W/aks.json" > "$OUT/aks-notice.txt"
for x in "Amazon Linux|https://explore.alas.aws.amazon.com/$CVE.html" "AWS bulletins|https://aws.amazon.com/security/security-bulletins/" "GKE bulletins|https://cloud.google.com/kubernetes-engine/security-bulletins" "Container-Optimized OS notes|https://cloud.google.com/container-optimized-os/docs/release-notes" "Red Hat|https://access.redhat.com/hydra/rest/securitydata/cve/$CVE.json"; do
  n=${x%%|*}; c=$(get "${x#*|}" "$W/p"); text "$W/p" > "$W/t"; rec "$n" "page" "HTTP $c, names the CVE: $(grep -q "$CVE" "$W/t" && echo yes || echo no)"
  grep -o ".\{0,300\}$CVE.\{0,900\}" "$W/t" | head -3 | sed "s/^/   [$n] /"; [ "$n" = "Amazon Linux" ] && cut -c1-6000 "$W/t"; [ "$n" = "Red Hat" ] && head -c 4000 "$W/p"; done
python3 - "$W" <<'PY' | while IFS=$'\t' read -r a b c; do rec "$a" "$b" "$c"; done
import html, re, subprocess, sys
def page(u):
    t = subprocess.run(["curl", "-sSL", "-m", "60", "-A", "Mozilla/5.0 (showmerit lab, one read)", u], capture_output=True, text=True).stdout
    return re.sub(r"\s+", " ", html.unescape(re.sub(r"<[^>]+>", " ", re.sub(r"(?is)<(script|style).*?</\1>", " ", t))))
t = page("https://explore.alas.aws.amazon.com/CVE-2026-145930.html")
part = t.split("Affected Packages", 1)[-1].split("CVSS Scores")[0]
for m in re.finditer(r"Amazon Linux 2023 (kernel[\d.]*) (?:(\d{4}-\d\d-\d\d) (ALAS2023-\d+-\d+) )?([A-Z][A-Za-z ]*?)(?= Amazon Linux|\s*$)", part):
    print(f"Amazon Linux 2023\tAmazon's CVE page, {m[1]}\t{' '.join(x for x in m.groups()[1:] if x)}")
for a in sorted(set(re.findall(r"ALAS2023-\d+-\d+", part))):
    q = page(f"https://alas.aws.amazon.com/AL2023/{a}.html"); v = sorted(set(re.findall(r"\bkernel(?:6\.\d+)?-(\d[\w.]*-[\w.]+?)\.x86_64", q)))
    print(f"Amazon Linux 2023\t{a}, packages\t{', '.join(v) or 'not readable'}")
PY
echo "== done"; sha256sum "$R"
