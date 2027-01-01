#!/usr/bin/env bash
# Runs inside ubuntu:24.04. Writes only facts that should be the same on every machine to results.tsv.
set -u
export LC_ALL=C
export DEBIAN_FRONTEND=noninteractive
R=/out/results.tsv; : > $R
row(){ printf '%s\t%s\n' "$1" "$2" >> $R; }
OLD=20.10192.1; NEW=20.12914.0
# pinned from the repository's signed Packages index: 20.10192.1 read 31 Dec 2026, 04:46 UTC (binary-amd64,
# 198,329,108 bytes; matched in our run 52912705579), 20.12914.0 read 1 Jan 2027, 06:05 UTC (binary-amd64, 198,962,680 bytes)
declare -A SUM=([20.10192.1]=0c9cffaaa1a3d0f8e52b950351eeb9338f110a67ebf2a2dfedb017aed05a2b61 [20.12914.0]=eba23f1f2c15e93b358158a7f6a74507b865f77c7aabdd56d8d7aecab01f06ba)
FPR=31DDDE24DDFAB679F42D7BD2BAA929FF1A7ECACE   # the fingerprint Anthropic's install page names
# ubuntu images delete downloaded .deb files after install; keep them so their sha256 can be checked
rm -f /etc/apt/apt.conf.d/docker-clean; echo 'Binary::apt::APT::Keep-Downloaded-Packages "true";' > /etc/apt/apt.conf.d/01keep
apt-get update -qq >/dev/null && apt-get install -y -qq curl gnupg python3 >/dev/null 2>&1
# 1. the key, as the docs say
curl -fsSLo /usr/share/keyrings/claude-desktop-archive-keyring.asc https://downloads.claude.ai/claude-desktop/key.asc
got=$(gpg --show-keys --with-colons /usr/share/keyrings/claude-desktop-archive-keyring.asc 2>/dev/null | awk -F: '/^fpr/{print $10}' | tr '\n' ' ' | sed 's/ $//')
row "signing key fingerprint" "$got"
[ "$got" = "$FPR" ] || { row "STOP" "key is not the one Anthropic's page names"; exit 1; }
echo "deb [arch=amd64,arm64 signed-by=/usr/share/keyrings/claude-desktop-archive-keyring.asc] https://downloads.claude.ai/claude-desktop/apt/stable stable main" > /etc/apt/sources.list.d/claude-desktop.list
apt-get update -qq > /out/apt-update.txt 2>&1; row "apt update exit" "$?"
row "versions the repository offers" "$(apt-cache madison claude-desktop | awk -F'|' '{gsub(/ /,"",$2);print $2}' | sort -V | tr '\n' ' ' | sed 's/ $//')"
row "candidate (what apt install or upgrade picks)" "$(apt-cache policy claude-desktop | awk '/Candidate:/{print $2}')"
# 2. a machine that has the previous stable version
apt-get install -y -qq --no-install-recommends claude-desktop=$OLD > /out/install-old.txt 2>&1; row "install $OLD exit" "$?"
row "installed before upgrade" "$(dpkg-query -W -f='${Version}' claude-desktop)"
cp /var/cache/apt/archives/claude-desktop_${OLD}_*.deb /tmp/old.deb
dpkg -L claude-desktop | sort > /tmp/files-old.txt
ASAR_OLD=$(dpkg -L claude-desktop | grep -E '/app\.asar$' | head -1); row "app.asar path" "$ASAR_OLD"
[ -n "$ASAR_OLD" ] && python3 /lab/asar_list.py "$ASAR_OLD" > /tmp/asar-old.txt
# 3. the command Anthropic's article gives
apt-get update -qq >/dev/null 2>&1
apt-get upgrade -y -qq > /out/upgrade.txt 2>&1; row "apt upgrade exit" "$?"
row "installed after upgrade" "$(dpkg-query -W -f='${Version}' claude-desktop)"
row "upgrade log names claude-desktop" "$(grep -c 'claude-desktop' /out/upgrade.txt)"
cp /var/cache/apt/archives/claude-desktop_${NEW}_*.deb /tmp/new.deb 2>/dev/null
for v in old new; do
  ver=$([ $v = old ] && echo $OLD || echo $NEW)
  s=$(sha256sum /tmp/$v.deb 2>/dev/null | cut -d' ' -f1)
  [ "$s" = "${SUM[$ver]}" ] && row "deb $ver sha256" "matches the pinned value" || row "deb $ver sha256" "DIFFERENT: $s"
done
dpkg -L claude-desktop | sort > /tmp/files-new.txt
ASAR_NEW=$(dpkg -L claude-desktop | grep -E '/app\.asar$' | head -1)
[ -n "$ASAR_NEW" ] && python3 /lab/asar_list.py "$ASAR_NEW" > /tmp/asar-new.txt
# 4. what changed in the package (names only)
row "package files, $OLD / $NEW" "$(wc -l < /tmp/files-old.txt) / $(wc -l < /tmp/files-new.txt)"
comm -23 /tmp/files-old.txt /tmp/files-new.txt > /out/package-files-gone.txt
comm -13 /tmp/files-old.txt /tmp/files-new.txt > /out/package-files-new.txt
row "package files gone / new" "$(wc -l < /out/package-files-gone.txt) / $(wc -l < /out/package-files-new.txt)"
if [ -s /tmp/asar-old.txt ] && [ -s /tmp/asar-new.txt ]; then
  cut -f1 /tmp/asar-old.txt | sort > /tmp/a-old; cut -f1 /tmp/asar-new.txt | sort > /tmp/a-new
  row "files inside app.asar, $OLD / $NEW" "$(wc -l < /tmp/a-old) / $(wc -l < /tmp/a-new)"
  comm -23 /tmp/a-old /tmp/a-new > /out/asar-files-gone.txt
  comm -13 /tmp/a-old /tmp/a-new > /out/asar-files-new.txt
  join -t $'\t' <(sort /tmp/asar-old.txt) <(sort /tmp/asar-new.txt) | awk -F'\t' '$2!=$4 || $3!=$5' | cut -f1 > /out/asar-files-changed.txt
  row "app.asar files gone / new / changed" "$(wc -l < /out/asar-files-gone.txt) / $(wc -l < /out/asar-files-new.txt) / $(wc -l < /out/asar-files-changed.txt)"
  # bundler chunks carry a random name each build (index.chunk-xxxxxxxx.js), so leave those out of the named lists
  nochunk(){ grep -v -E 'chunk-[0-9a-z]{8}\.js' "$1" | tr '\n' ' ' | sed 's/ $//'; }
  row "app.asar files gone, chunks left out" "$(nochunk /out/asar-files-gone.txt)"
  row "app.asar files new, chunks left out" "$(nochunk /out/asar-files-new.txt)"
  row "app.asar chunk files, $OLD / $NEW" "$(grep -c -E 'chunk-[0-9a-z]{8}\.js' /tmp/a-old) / $(grep -c -E 'chunk-[0-9a-z]{8}\.js' /tmp/a-new)"
  # whole lists (path, size, header hash) for both versions; the job log cuts files, the run's artifact has them whole
  cp /tmp/asar-old.txt /out/asar-list-$OLD.txt; cp /tmp/asar-new.txt /out/asar-list-$NEW.txt
  # the same lists with build hashes taken out of the names (vite, bundler and font hashes), each name once
  python3 /lab/asar_norm.py /tmp/asar-old.txt > /tmp/n-old; python3 /lab/asar_norm.py /tmp/asar-new.txt > /tmp/n-new
  comm -23 /tmp/n-old /tmp/n-new > /out/asar-names-gone-hashes-out.txt
  comm -13 /tmp/n-old /tmp/n-new > /out/asar-names-new-hashes-out.txt
  row "app.asar names gone / new, build hashes taken out" "$(wc -l < /out/asar-names-gone-hashes-out.txt) / $(wc -l < /out/asar-names-new-hashes-out.txt)"
  row "app.asar names gone, build hashes taken out" "$(tr '\n' ' ' < /out/asar-names-gone-hashes-out.txt | sed 's/ $//')"
  row "app.asar names new, build hashes taken out" "$(tr '\n' ' ' < /out/asar-names-new-hashes-out.txt | sed 's/ $//')"
fi
cp /tmp/files-old.txt /out/package-files-$OLD.txt; cp /tmp/files-new.txt /out/package-files-$NEW.txt
# 5. names people asked about (Hacker News, 31 Dec 2026): a match on the path only, nothing is opened or decoded
PAT='glisten|summit|sift'
for v in old new; do
  ver=$([ $v = old ] && echo $OLD || echo $NEW)
  { grep -i -E "$PAT" /tmp/files-$v.txt; [ -s /tmp/a-$v ] && grep -i -E "$PAT" /tmp/a-$v | sed 's|^|app.asar:|'; } > /out/name-match-$ver.txt
  row "paths containing glisten, summit or sift, $ver" "$(wc -l < /out/name-match-$ver.txt): $(tr '\n' ' ' < /out/name-match-$ver.txt | sed 's/ $//')"
done
# native parts outside the asar (.node files), by name and sha256
for v in old new; do mkdir -p /tmp/x-$v; dpkg-deb -x /tmp/$v.deb /tmp/x-$v; (cd /tmp/x-$v && find . -name '*.node' -type f -exec sha256sum {} + | sort -k2) > /out/native-$v.txt; done
# .node files outside app.asar (inside it they show in the asar lists)
row "native .node files outside app.asar, $OLD / $NEW" "$(wc -l < /out/native-old.txt) / $(wc -l < /out/native-new.txt)"
row "native .node files only in $OLD" "$(comm -23 <(awk '{print $2}' /out/native-old.txt) <(awk '{print $2}' /out/native-new.txt) | tr '\n' ' ' | sed 's/ $//')"
row "native .node files only in $NEW" "$(comm -13 <(awk '{print $2}' /out/native-old.txt) <(awk '{print $2}' /out/native-new.txt) | tr '\n' ' ' | sed 's/ $//')"
row "native .node files changed" "$(join -1 2 -2 2 <(sort -k2 /out/native-old.txt) <(sort -k2 /out/native-new.txt) | awk '$2!=$3{print $1}' | tr '\n' ' ' | sed 's/ $//')"
exit 0
