#!/usr/bin/env bash
# OpenCode 2.5.1 (the last Electron desktop app) against the newest native release (NEW=latest, or set a version) on Linux: installer size, installed
# size, whether the .deb opens a window on a clean system, memory of every process the app starts, and whether that
# memory grows while nobody touches it. No model key, no sign-in, no prompt is sent. Needs an Ubuntu machine you can
# throw away, with sudo, Docker, curl, jq and python3. A GitHub runner has no graphics card, so the window is drawn by
# the CPU: memory here is not what a laptop with a GPU would show.
set -euo pipefail
cd "$(dirname "$0")"
OUT=${OUT:-evidence/local}; mkdir -p "$OUT/shots"; OUT=$(cd "$OUT" && pwd)
OLD=${OLD:-2.5.1}; NEW=${NEW:-latest}; REPO=anomalyco/opencode; ROUNDS=${ROUNDS:-3}; WAIT=${WAIT:-60}; IDLE=${IDLE:-180}
W=$(mktemp -d); chmod 755 "$W"; R=$OUT/results.tsv; M=$OUT/measured.tsv; : >"$R"; : >"$M"; : >"$OUT/clean-system.txt"
exec > >(tee "$OUT/run.log") 2>&1
row() { printf '%s\t%s\t%s\n' "$1" "$2" "$3" | tee -a "$R"; }      # must be the same in both runs
mea() { printf '%s\t%s\t%s\n' "$1" "$2" "$3" | tee -a "$M"; }      # timings and memory, differ a little
api() { curl -fsSL --retry 3 ${GH_TOKEN:+-H "Authorization: Bearer $GH_TOKEN"} "https://api.github.com/$1"; }
date -u +"start %FT%TZ"; lsb_release -ds; uname -r; nproc; free -m | sed -n 2p

echo "== 1. The maker's release pages"
latest=$(api "repos/$REPO/releases/latest" | jq -r .tag_name); echo "newest release today: $latest"
[ "$NEW" = latest ] && NEW=${latest#v}; row "newest release" "at run time" "v$NEW is newest: $([ "v$NEW" = "$latest" ] && echo yes || echo "no, $latest")"
for v in $OLD $NEW; do
  api "repos/$REPO/releases/tags/v$v" >"$W/$v.json"
  row "release v$v" published "$(jq -r .published_at "$W/$v.json")"
  row "release v$v" prerelease "$(jq -r .prerelease "$W/$v.json")"
  jq -r '.assets[] | [.name, .size, (.digest // "none")] | @tsv' "$W/$v.json" | sort >"$OUT/assets-$v.tsv"
done
jq -r .body "$W/$NEW.json" | grep -niE 'electron|rune|faster|smaller|installer|linux|gpu|memory|RAM|deb' | cut -c1-600 | head -40 >"$OUT/release-notes-desktop-lines.txt" || true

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
export DEBIAN_FRONTEND=noninteractive NEEDRESTART_MODE=l NEEDRESTART_SUSPEND=1
apti() { local t; for t in 1 2 3; do sudo -E apt-get install -y -qq "$@" >"$W/apt.log" 2>&1 && return 0; sleep 10; done; tail -20 "$W/apt.log"; return 1; }
sudo apt-get update -qq >/dev/null 2>&1 || true; apti xvfb xdotool imagemagick openbox dbus dbus-x11 x11-utils
for v in $OLD $NEW; do
  n=$(awk -F'\t' '$1 ~ /desktop.*(amd64|x86_64|x64)\.deb$/ {print $1; exit}' "$OUT/assets-$v.tsv")
  [ -n "$n" ] || { echo "no Linux amd64 .deb in v$v"; exit 1; }
  curl -fsSL --retry 3 -o "$W/$v.deb" "https://github.com/$REPO/releases/download/v$v/$n"; chmod 644 "$W/$v.deb"
  want=$(awk -F'\t' -v n="$n" '$1==n {print $3}' "$OUT/assets-$v.tsv"); got=sha256:$(sha256sum "$W/$v.deb" | cut -d' ' -f1)
  [ "$want" = "$got" ] || { echo "checksum differs for $n: $want $got"; exit 1; }
  row "v$v" deb_sha256 "$got"; row "v$v" deb_bytes "$(stat -c %s "$W/$v.deb")"
  mkdir "$W/$v"; dpkg-deb -x "$W/$v.deb" "$W/$v"; dpkg-deb -I "$W/$v.deb" >"$OUT/deb-$v.txt"
  row "v$v" unpacked_bytes "$(find "$W/$v" -type f -printf '%s\n' | awk '{s+=$1} END {printf "%d", s}')"
  row "v$v" electron_files "$(find "$W/$v" -type f \( -name '*.pak' -o -name 'app.asar' -o -name 'v8_context_snapshot.bin' \) | wc -l)"
  dpkg-deb -f "$W/$v.deb" Depends Recommends >"$W/dep"
  row "v$v" deb_names_libxkbcommon-x11-0 "$(grep -q 'libxkbcommon-x11-0' "$W/dep" && echo yes || echo no)"
  find "$W/$v" -type f -printf '%s\t%P\n' | sort -rn >"$W/files"; head -12 "$W/files" >"$OUT/biggest-files-$v.tsv"; rm -rf "${W:?}/$v"
done

echo "== 4. A clean system on X11: does 'apt install ./file.deb' bring everything $NEW needs to open a window?"
cat >"$W/inbox.sh" <<'B'
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq >/dev/null 2>&1; apt-get install -y -qq /lab/new.deb >/tmp/a.log 2>&1 || { tail -5 /tmp/a.log; echo "RESULT apt install failed"; exit; }
apt-get install -y -qq --no-install-recommends xvfb xdotool dbus procps >/dev/null 2>&1; useradd -m u
cat >/try.sh <<'T'
cd; Xvfb :9 -screen 0 1280x800x24 >/dev/null 2>&1 &
sleep 2; export DISPLAY=:9; dbus-run-session -- /usr/bin/opencode >/tmp/u.log 2>&1 &
for i in $(seq 40); do xdotool search --onlyvisible --name "[Oo]pen[Cc]ode" 2>/dev/null | grep -q . && { echo "window"; exit; }; sleep 1; done; echo "no window in 40 s"
T
try() { rm -f /tmp/u.log /tmp/.X9-lock /tmp/.X11-unix/X9; su u -c 'bash /try.sh' >/tmp/o 2>/dev/null; tail -1 /tmp/o; pkill -u u; sleep 2; }
has() { dpkg-query -W -f '${db:Status-Status}' "$1" 2>/dev/null | grep -qx installed && echo installed || echo "not installed"; }
logs() { sed "s/^/$1 /" /tmp/u.log | cut -c1-400 | tail -5; }
echo "PKG after apt install, libxkbcommon-x11-0: $(has libxkbcommon-x11-0)"
echo "RESULT after apt install: $(try)"; grep -oE 'lib[a-z0-9-]+\.so[.0-9]* could not be loaded' /tmp/u.log | sort -u | sed 's/^/MSG /'; logs LOG1
apt-get install -y -qq --no-install-recommends libxkbcommon-x11-0 >/dev/null 2>&1
echo "RESULT with libxkbcommon-x11-0 added: $(try)"; logs LOG2
apt-get install -y -qq --no-install-recommends mesa-vulkan-drivers libvulkan1 libgl1-mesa-dri libegl1 >/dev/null 2>&1
echo "RESULT with a software graphics driver added too: $(try)"; logs LOG3
B
chmod 644 "$W/inbox.sh"
for img in ubuntu:24.04 ubuntu:26.04 debian:13; do
  timeout 420 docker run --rm -v "$W/$NEW.deb:/lab/new.deb:ro" -v "$W/inbox.sh:/inbox.sh:ro" "$img" bash /inbox.sh >"$W/box.txt" 2>&1 || true
  { echo "## $img"; cat "$W/box.txt"; } | tee -a "$OUT/clean-system.txt"
  while read -r l; do row "clean $img" x11 "$l"; done < <(grep -E '^(PKG|RESULT|MSG)' "$W/box.txt")
done

echo "== 5. Install $OLD, start it, then upgrade to $NEW with apt, and count every process each one starts"
Xvfb :77 -screen 0 1440x900x24 >/dev/null 2>&1 & XP=$!
sleep 2; export DISPLAY=:77; openbox >/dev/null 2>&1 & OP=$!
trap 'kill $OP $XP 2>/dev/null || true' EXIT
cat >"$W/tree.py" <<'P'
# Memory of every process in the app's own control group, so nothing that detaches is missed.
# PSS splits memory that processes share; private is what only that process has.
import sys
rows=[]
try: pids=open(f"/sys/fs/cgroup/system.slice/{sys.argv[1]}.scope/cgroup.procs").read().split()
except OSError: pids=[]
for p in pids:
    try:
        s={l.split(":")[0]:int(l.split()[1]) for l in open(f"/proc/{p}/smaps_rollup") if l.rstrip().endswith("kB")}
        cmd=open(f"/proc/{p}/cmdline","rb").read().replace(b"\0",b" ").decode(errors="replace").strip()
        st=open(f"/proc/{p}/stat").read().rsplit(")",1)[1].split()
    except (OSError,ValueError,IndexError): continue
    if "dbus-" in cmd.split(" ")[0]: continue
    part="server" if "opencode-cli" in cmd.split(" ")[0] else "window"
    rows.append((part,s["Pss"],s["Private_Clean"]+s["Private_Dirty"],int(st[11])+int(st[12]),cmd[:150]))
if sys.argv[2]=="total":
    f=lambda part,i:round(sum(r[i] for r in rows if part in(r[0],"all"))/1024)
    print(len(rows),f("window",1),f("server",1),sum(r[3] for r in rows),f("window",2))
else:
    for r in sorted(rows,key=lambda r:-r[1]): print(r[0],f"{r[1]/1024:.0f} MB PSS",f"{r[2]/1024:.0f} MB private",r[4].replace(sys.argv[3],"$W"),sep="\t")
P
total() { sudo python3 "$W/tree.py" "$1" total || echo "0 0 0 0 0"; }
for v in $OLD $NEW; do
  apti "$W/$v.deb"; if [ "$v" = "$NEW" ]; then apti libxkbcommon-x11-0 mesa-vulkan-drivers libvulkan1 libgl1-mesa-dri; fi
  row installed version "$(dpkg-query -W -f '${Version}' opencode)"
  bin=$({ grep -rhi '^Exec=.*opencode' /usr/share/applications || true; } | sed -E 's/^Exec=//; s/ %[a-zA-Z]//g' | sort -u | head -1); echo "starts with: $bin"
  for i in $(seq "$ROUNDS"); do
    h=$W/home-$v-$i; mkdir -p "$h"; tag=oc$i-${v//./-}; t0=$(date +%s%N)
    ( cd "$h"; exec sudo systemd-run -q --scope --unit="$tag" --uid="$(id -u)" --gid="$(id -g)" env -u GH_TOKEN -u GITHUB_TOKEN -u OUT DISPLAY=:77 HOME="$h" XDG_CONFIG_HOME="$h/c" XDG_DATA_HOME="$h/d" XDG_CACHE_HOME="$h/k" XDG_STATE_HOME="$h/s" dbus-run-session -- $bin ) >"$W/$tag.log" 2>&1 &
    win=none; for _ in $(seq 600); do w=$(xdotool search --onlyvisible --name '[Oo]pen[Cc]ode' 2>/dev/null | head -1 || true); [ -n "$w" ] && { win=$(( ($(date +%s%N)-t0)/1000000 )); break; }; sleep 0.05; done
    mea "v$v round $i" window_after_ms "$win"; sleep "$WAIT"
    read -r n a s c1 p < <(total "$tag")
    mea "v$v round $i" processes "$n"; mea "v$v round $i" window_pss_mb "$a"; mea "v$v round $i" server_pss_mb "$s"; mea "v$v round $i" all_pss_mb "$((a+s))"; mea "v$v round $i" window_private_mb "$p"
    sudo python3 "$W/tree.py" "$tag" list "$W" | tee "$OUT/processes-$v-round$i.txt" || true
    if [ "$i" = 1 ]; then { echo '$ for p in $(pgrep opencode); do echo "$(awk '"'"'/^Pss:/ {print int($2/1024)}'"'"' /proc/$p/smaps_rollup) MB  $(cat /proc/$p/comm)"; done 2>/dev/null | awk '"'"'{s+=$1; print} END {print s " MB  total"}'"'"''; for p in $(pgrep opencode); do echo "$(awk '/^Pss:/ {print int($2/1024)}' /proc/$p/smaps_rollup) MB  $(cat /proc/$p/comm)"; done 2>/dev/null | awk '{s+=$1; print} END {print s " MB  total"}'; } | tee "$OUT/reader-pss-$v.txt"; fi
    if [ "$i" = 1 ]; then { echo "\$ ps -eo rss,comm | awk '/opencode/ {print int(\$1/1024) \" MB  \" \$2}'"; ps -eo rss,comm | awk '/opencode/ {print int($1/1024) " MB  " $2}'; } | tee "$OUT/reader-ps-$v.txt"; fi
    sleep 20; read -r _ _ _ c2 _ < <(total "$tag"); mea "v$v round $i" idle_cpu_percent_of_one_core "$(python3 -c "print(round(($c2-$c1)/20,1))")"
    if [ "$i" = "$ROUNDS" ]; then sleep "$IDLE"; read -r _ a2 s2 _ _ < <(total "$tag"); mea "v$v round $i" "window_pss_mb_after_$((20+IDLE))_more_seconds" "$a2"; mea "v$v round $i" "server_pss_mb_after_$((20+IDLE))_more_seconds" "$s2"; fi
    mea "v$v round $i" written_to_home_mb "$(du -sm "$h" | cut -f1)"
    import -window root "$OUT/shots/$v-round$i.png" || true
    if [ "$i" = 1 ]; then
      convert "$OUT/shots/$v-round$i.png" -resize 640x -quality 28 "$W/s.jpg" && base64 -w0 "$W/s.jpg" >"$OUT/screen-$v.jpg.b64" || true
      tail -25 "$W/$tag.log" | cut -c1-300 >"$OUT/app-log-$v.txt" || true
      find "$h" -type f -size +1M -printf '%s\t%P\n' | sort -rn >"$W/files"; head -15 "$W/files" >"$OUT/home-files-$v.tsv"
    fi
    sudo systemctl stop "$tag.scope" || true; sleep 4
  done
done
python3 -I - "$M" "$OLD" "$NEW" <<'P' >"$W/verdicts"
import sys
d={}
for l in open(sys.argv[1]):
    a,k,x=l.rstrip("\n").split("\t"); v=a.split()[0][1:]
    d.setdefault((v,k),[]).append(float(x) if x.replace(".","").isdigit() else None)
o,n=sys.argv[2:]
for v in (o,n): print("verdict",f"{v} opened a window in every round","yes" if None not in d[(v,"window_after_ms")] else "no",sep="\t")
for k in ("window_pss_mb","server_pss_mb","all_pss_mb"):
    a,b=d[(o,k)],d[(n,k)]
    print("verdict",f"{k}: every {n} round below every {o} round","yes" if max(b)<min(a) else "no",sep="\t")
P
while IFS=$'\t' read -r a b c; do row "$a" "$b" "$c"; done <"$W/verdicts"
date -u +"end %FT%TZ"; sha256sum "$R" | cut -d' ' -f1
