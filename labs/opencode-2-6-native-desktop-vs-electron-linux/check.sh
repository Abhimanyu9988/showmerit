#!/usr/bin/env bash
# OpenCode 2.5.1 (the last Electron desktop app) against 2.6.0 (the native one) on Linux: installer size, installed
# size, memory of every process the app starts, time to the first window. No model key, no sign-in, no prompt is sent.
# Needs an Ubuntu 24.04 machine with sudo, curl, jq and python3. A GitHub runner has no graphics card, so the window is
# drawn by the CPU: memory here is not what a laptop with a GPU would show.
set -euo pipefail
cd "$(dirname "$0")"
OUT=${OUT:-evidence/local}; mkdir -p "$OUT/shots"; OUT=$(cd "$OUT" && pwd)
OLD=${OLD:-2.5.1}; NEW=${NEW:-2.6.0}; REPO=anomalyco/opencode; ROUNDS=${ROUNDS:-3}; WAIT=${WAIT:-60}
W=$(mktemp -d); R=$OUT/results.tsv; M=$OUT/measured.tsv; : >"$R"; : >"$M"
exec > >(tee "$OUT/run.log") 2>&1
row() { printf '%s\t%s\t%s\n' "$1" "$2" "$3" | tee -a "$R"; }      # must be the same in both runs
mea() { printf '%s\t%s\t%s\n' "$1" "$2" "$3" | tee -a "$M"; }      # timings and memory, differ a little
api() { curl -fsSL ${GH_TOKEN:+-H "Authorization: Bearer $GH_TOKEN"} "https://api.github.com/$1"; }
date -u +"start %FT%TZ"; lsb_release -ds; uname -r; nproc; free -m | sed -n 2p; ldd --version | head -1

echo "== 1. The maker's release pages"
for v in $OLD $NEW; do
  api "repos/$REPO/releases/tags/v$v" >"$W/$v.json"
  row "release v$v" published "$(jq -r .published_at "$W/$v.json")"
  row "release v$v" prerelease "$(jq -r .prerelease "$W/$v.json")"
  jq -r '.assets[] | [.name, .size, (.digest // "none")] | @tsv' "$W/$v.json" | sort >"$OUT/assets-$v.tsv"
  row "release v$v" files "$(wc -l <"$OUT/assets-$v.tsv")"
done
jq -r .body "$W/$NEW.json" | grep -niE 'electron|rune|faster|smaller|installer|MB|linux|gpu|memory' | cut -c1-400 | head -40 >"$OUT/release-notes-desktop-lines.txt" || true
curl -fsSL https://opencode.ai/changelog/v$NEW -o "$W/changelog.html" && python3 -I - "$W/changelog.html" >"$OUT/changelog-desktop-lines.txt" <<'P' || echo "changelog page not read"
import re,sys,html
t=open(sys.argv[1],encoding="utf-8",errors="replace").read()
t=re.sub(r"<(script|style)\b.*?</\1>"," ",t,flags=re.S); t=html.unescape(re.sub(r"<[^>]+>","\n",t))
seen=set()
for l in (x.strip() for x in t.splitlines()):
    if l not in seen and re.search(r"Electron|Rune|faster|smaller|glibc|Task Manager|AppImage",l): seen.add(l); print(l[:400])
P

echo "== 2. Download size of every desktop file, old against new"
python3 -I - "$OUT/assets-$OLD.tsv" "$OUT/assets-$NEW.tsv" <<'P' | tee "$OUT/sizes.tsv"
import sys
r=lambda p:{l.split("\t")[0]:int(l.split("\t")[1]) for l in open(p)}
a,b=r(sys.argv[1]),r(sys.argv[2])
print("file\told bytes\tnew bytes\tchange %")
for n in sorted(set(a)|set(b)):
    if "desktop" not in n or n.endswith((".yml",".sig",".json",".blockmap",".yaml",".sha256")): continue
    x,y=a.get(n),b.get(n)
    print(n,x if x else "-",y if y else "-",f"{(y-x)/x*100:.1f}" if x and y else "-",sep="\t")
P

echo "== 3. The Linux .deb of each: checksum, then unpacked size"
sudo apt-get update -qq; sudo DEBIAN_FRONTEND=noninteractive apt-get install -y -qq xvfb xdotool imagemagick openbox dbus-x11 mesa-vulkan-drivers libvulkan1 libgl1-mesa-dri x11-utils >/dev/null
for v in $OLD $NEW; do
  n=$(awk -F'\t' '$1 ~ /desktop.*(amd64|x86_64|x64)\.deb$/ {print $1}' "$OUT/assets-$v.tsv" | head -1)
  [ -n "$n" ] || { echo "no Linux amd64 .deb in v$v"; exit 1; }
  curl -fsSL -o "$W/$v.deb" "https://github.com/$REPO/releases/download/v$v/$n"
  want=$(awk -F'\t' -v n="$n" '$1==n {print $3}' "$OUT/assets-$v.tsv"); got=sha256:$(sha256sum "$W/$v.deb" | cut -d' ' -f1)
  [ "$want" = "$got" ] || { echo "checksum differs for $n: $want $got"; exit 1; }
  row "v$v" deb "$n"; row "v$v" deb_sha256 "$got"; row "v$v" deb_bytes "$(stat -c %s "$W/$v.deb")"
  mkdir "$W/$v"; dpkg-deb -x "$W/$v.deb" "$W/$v"; dpkg-deb -I "$W/$v.deb" >"$OUT/deb-$v.txt"
  row "v$v" unpacked_bytes "$(find "$W/$v" -type f -printf '%s\n' | awk '{s+=$1} END {print s}')"
  row "v$v" electron_files "$(find "$W/$v" -type f \( -name '*.pak' -o -name 'app.asar' -o -name 'v8_context_snapshot.bin' \) | wc -l)"
  find "$W/$v" -type f -printf '%s\t%P\n' | sort -rn | head -12 >"$OUT/biggest-files-$v.tsv"
  grep -h '^Exec' -r "$W/$v/usr/share/applications" >"$OUT/desktop-entry-$v.txt" || true; cat "$OUT/desktop-entry-$v.txt"
done

echo "== 4. Start each one, count every process it starts"
python3 -c 'print()' ; Xvfb :77 -screen 0 1440x900x24 >/dev/null 2>&1 & XP=$!
trap 'kill $XP 2>/dev/null || true' EXIT; sleep 2; export DISPLAY=:77; openbox >/dev/null 2>&1 &
cat >"$W/tree.py" <<'P'
# PSS (shared memory split between its users) of every process in the app's own session, so helpers that detach count too
import os,sys
tag=sys.argv[1].encode(); tot=0; rows=[]
for p in filter(str.isdigit,os.listdir("/proc")):
    try:
        if b"LAB_TAG="+tag not in open(f"/proc/{p}/environ","rb").read().split(b"\0"): continue
        s={l.split(":")[0]:int(l.split()[1]) for l in open(f"/proc/{p}/smaps_rollup") if ":" in l and l.rstrip().endswith("kB")}
        cmd=open(f"/proc/{p}/cmdline","rb").read().replace(b"\0",b" ").decode(errors="replace").strip()
        st=open(f"/proc/{p}/stat").read().rsplit(")",1)[1].split()
    except (OSError,ValueError): continue
    rows.append((s["Pss"],s["Rss"],int(st[11])+int(st[12]),cmd[:170])); tot+=s["Pss"]
mode=sys.argv[2]
if mode=="total": print(len(rows),round(tot/1024),round(sum(r[1] for r in rows)/1024),sum(r[2] for r in rows))
else:
    for r in sorted(rows,reverse=True): print(round(r[0]/1024),"MB PSS",round(r[1]/1024),"MB RSS",r[3].replace(sys.argv[3],"$W"),sep="\t")
P
for i in $(seq "$ROUNDS"); do for v in $OLD $NEW; do
  ex=$(sed -n 's/^Exec=//p' "$OUT/desktop-entry-$v.txt" | head -1 | sed -E 's/ %[a-zA-Z]//g'); bin=$(echo "$ex" | sed -E 's/^"?([^"]+)"?.*/\1/; s/ --.*//')
  case $bin in /*) bin=$W/$v$bin;; *) bin=$W/$v/usr/bin/$bin;; esac
  [ -x "$bin" ] || bin=$(readlink -m "$W/$v/$(readlink "$bin" 2>/dev/null || echo none)")
  [ -x "$bin" ] || { echo "program not found for v$v: $ex"; find "$W/$v" -type f -perm -u+x | head; exit 1; }
  h=$W/home-$v-$i; mkdir -p "$h"; tag=oc-$v-$i; extra=(); [ "$v" = "$OLD" ] && extra=(--no-sandbox)
  t0=$(date +%s%N)
  ( cd "$h"; exec env -u GH_TOKEN -u GITHUB_TOKEN HOME="$h" XDG_CONFIG_HOME="$h/c" XDG_DATA_HOME="$h/d" XDG_CACHE_HOME="$h/k" XDG_STATE_HOME="$h/s" LAB_TAG=$tag dbus-run-session -- "$bin" "${extra[@]}" ) >"$W/$tag.log" 2>&1 &
  win=none; for _ in $(seq 600); do w=$(xdotool search --onlyvisible --name '.*[Oo]pen[Cc]ode.*' 2>/dev/null | head -1 || true); [ -n "$w" ] && { win=$(( ($(date +%s%N)-t0)/1000000 )); break; }; sleep 0.05; done
  mea "v$v round $i" first_window_ms "$win"
  sleep "$WAIT"; set -- $(python3 "$W/tree.py" $tag total)
  c1=$4; mea "v$v round $i" processes "$1"; mea "v$v round $i" memory_pss_mb "$2"; mea "v$v round $i" memory_rss_sum_mb "$3"
  sleep 20; set -- $(python3 "$W/tree.py" $tag total); mea "v$v round $i" idle_cpu_percent_of_one_core "$(python3 -c "print(round(($4-$c1)/20,1))")"
  python3 "$W/tree.py" $tag list "$W" >"$OUT/processes-$v-round$i.txt"; cat "$OUT/processes-$v-round$i.txt"
  import -window root "$OUT/shots/$v-round$i.png" || true
  if [ $i = 1 ]; then convert "$OUT/shots/$v-round$i.png" -resize 720x -quality 45 "$W/s.jpg"; base64 -w0 "$W/s.jpg" >"$OUT/screen-$v.jpg.b64"; tail -25 "$W/$tag.log" | cut -c1-300 >"$OUT/app-log-$v.txt"; fi
  for p in $(grep -lzx "LAB_TAG=$tag" /proc/[0-9]*/environ 2>/dev/null | cut -d/ -f3); do kill "$p" 2>/dev/null || true; done; sleep 4
  for p in $(grep -lzx "LAB_TAG=$tag" /proc/[0-9]*/environ 2>/dev/null | cut -d/ -f3); do kill -9 "$p" 2>/dev/null || true; done; sleep 1
done; done
date -u +"end %FT%TZ"; sha256sum "$R"
