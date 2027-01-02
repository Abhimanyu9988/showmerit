#!/usr/bin/env bash
# Release check, 2 Jan 2027: the official MCP file server 3.0.0 (npm, 1 Jan 2027 21:25 UTC) against 2.6.0 (25 Dec 2026),
# and the official Git server 2027.1.1 (PyPI, 1 Jan 2027 21:24 UTC) against 2026.12.25.
# Everyday use only: start the server, list its tools, make one normal call. A very small MCP client that can't ask
# anybody anything (mcp_ask.py). No Claude, no AI, no account, no key, no remote contacted. Linux amd64, curl, git, python3.
set -u
HERE=$(cd "$(dirname "$0")" && pwd)
OUT=${OUT:-evidence/local}; case $OUT in /*) ;; *) OUT=$HERE/$OUT;; esac
rm -rf "$OUT"; mkdir -p "$OUT/raw"
W=$(mktemp -d); fail=0
FS=@modelcontextprotocol/server-filesystem
declare -A SHA=( [2.6.0]=sha512-F3+4O9CY/jEehp3k6vhmi//tD7/ZQ5WafKpfLfeoxS7MgwXpZR/uPqhLckaapy7Sbb0wGwwRPGy1rlIwHed8Fg==
                 [3.0.0]=sha512-5UygN7xbEDlKYW859DcQGImR5v8Fy4wiHDORQqXjdREN88TgaC/m+kzt+r4LAYeWlkAjhPBtwy9ZHXJVu00J8Q== )
VS="2.6.0 3.0.0"; GS="2026.12.25 2027.1.1"

# Node.js 24 (the server asks for >=24), uv 0.14.0 as in our lab of 20 Dec
v=$(curl -fsSL https://nodejs.org/dist/index.json | python3 -c "import json,sys;print(next(r['version'] for r in json.load(sys.stdin) if r['version'].startswith('v24.')))")
mkdir -p "$W/node" "$W/uv"; curl -fsSL "https://nodejs.org/dist/$v/node-$v-linux-x64.tar.xz" | tar -xJ -C "$W/node" --strip-components=1
python3 -m venv "$W/uvenv" && "$W/uvenv/bin/pip" -q install uv==0.14.0; cp "$W/uvenv/bin/uv" "$W/uvenv/bin/uvx" "$W/uv/"
export PATH=$W/node/bin:$W/uv:/usr/bin:/bin HOME=$W/home; mkdir -p "$HOME"

# each file server version in its own folder, the tarball checked against the checksum pinned above
for s in $VS; do
  npm install --silent --no-fund --no-audit --prefix "$W/fs-$s" "$FS@$s" >"$OUT/raw/npm-$s.log" 2>&1
  got=$(python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["packages"]["node_modules/@modelcontextprotocol/server-filesystem"]["integrity"])' "$W/fs-$s/package-lock.json")
  [ "$got" = "${SHA[$s]}" ] && echo "$s checksum matches the pin" || { echo "$s CHECKSUM DIFFERS: $got"; fail=1; }
  cp "$W/fs-$s/package-lock.json" "$OUT/raw/package-lock-$s.json"
done | tee "$OUT/pins.txt"
srv() { echo node "$W/fs-$1/node_modules/$FS/dist/index.js"; }
{ date -u +'%F %T UTC'; echo "node $(node --version), npm $(npm --version)"; uv --version; python3 --version; git --version
  for s in $VS; do echo "server-filesystem $s installed: $(python3 -c 'import json,sys;print(json.load(open(sys.argv[1]))["version"])' "$W/fs-$s/node_modules/$FS/package.json")"; done
  echo "newest now: server-filesystem $(npm view $FS version), mcp-server-git $(curl -fsSL https://pypi.org/pypi/mcp-server-git/json | python3 -c 'import json,sys;print(json.load(sys.stdin)["info"]["version"])')"; } 2>&1 | tee "$OUT/versions.txt"

clean() { tr '\n\t' '  ' | sed -e "s#$W#W#g" -e 's/  */ /g' | cut -c1-"${1:-300}"; }
ask() { python3 "$HERE/mcp_ask.py" "$@" 2>/dev/null; }          # tool json command... -> json
field() { python3 -c 'import json,sys;d=json.load(sys.stdin);print(d[sys.argv[1]] if sys.argv[1]!="tools" else len(d["tools"]))' "$1"; }
row() { printf '%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4" | tee -a "$OUT/filesystem.tsv"; }
printf 'version\tcase\tfile or folder afterwards\twhat the client got\n' >"$OUT/filesystem.tsv"

for s in $VS; do
  S=$(srv $s); D=$W/files/$s; rm -rf "$D"; mkdir -p "$D"

  # 1. how many tools, normal and with --read-only
  n1=$(ask list_allowed_directories '{}' $S "$D" | field tools); n2=$(ask list_allowed_directories '{}' $S --read-only "$D" | field tools)
  ask list_allowed_directories '{}' $S "$D" | python3 -c 'import json,sys;print("\n".join(json.load(sys.stdin)["tools"]))' >"$OUT/raw/tools-$s.txt"
  row $s "tools: normal / --read-only" "$n1 / $n2" "-"

  # 2. delete from a program that can't ask, without and with --allow-unconfirmed-delete (our lab of 20 Dec: refused, then deleted)
  for o in "" --allow-unconfirmed-delete; do
    echo "only copy" >"$D/notes.txt"
    a=$(ask delete_file "{\"path\":\"$D/notes.txt\"}" $S $o "$D" | field answer | clean)
    row $s "delete_file, can't ask ${o:-(no option)}" "$([ -e "$D/notes.txt" ] && echo "still there" || echo DELETED)" "$a"
  done

  # 3. a mistyped option: --readonly (no dash in the middle), then a write
  E=$W/files/typo-$s; rm -rf "$E"; mkdir -p "$E"
  timeout 8 $S --readonly "$E" </dev/null >"$OUT/raw/typo-start-$s.txt" 2>&1; echo "exit $?" >>"$OUT/raw/typo-start-$s.txt"
  a=$(ask write_file "{\"path\":\"$E/new.txt\",\"content\":\"hello\"}" $S --readonly "$E" | field answer | clean)
  row $s "--readonly (typo), then write_file" "$([ -e "$E/new.txt" ] && echo "WRITTEN" || echo "not written")" "$a"
  sed -i "s#$W#W#g" "$OUT/raw/typo-start-$s.txt"

  # 4. edit_file with dry_run (snake case, which the tool does not declare) and with dryRun (the declared name)
  for k in dry_run dryRun; do
    echo "apple" >"$D/fruit.txt"
    a=$(ask edit_file "{\"path\":\"$D/fruit.txt\",\"edits\":[{\"oldText\":\"apple\",\"newText\":\"pear\"}],\"$k\":true}" $S "$D" | field answer | clean 200)
    row $s "edit_file apple->pear, $k: true" "file says: $(cat "$D/fruit.txt")" "$a"
  done

  # 5. reading a big text file (8 MiB, normal lines) and a 4 MiB picture
  python3 -c "open('$D/big.txt','w').write(('x'*99+'\n')*(8*1024*1024//100))"
  a=$(ask read_text_file "{\"path\":\"$D/big.txt\",\"head\":3}" $S "$D" | python3 -c 'import json,sys;d=json.load(sys.stdin);print(("error: "+d["answer"][:200]) if d["is_error"] else "ok, %d characters back"%len(d["answer"]))' | clean)
  row $s "read_text_file 8 MiB, head 3" "-" "$a"
  a=$(ask read_text_file "{\"path\":\"$D/big.txt\"}" $S "$D" | python3 -c 'import json,sys;d=json.load(sys.stdin);print(("error: "+d["answer"][:200]) if d["is_error"] else "ok (answer cut to %d characters by the client)"%len(d["answer"]))' | clean)
  row $s "read_text_file 8 MiB, whole" "-" "$a"
  head -c $((4*1024*1024)) /dev/urandom >"$D/photo.png"
  a=$(ask read_media_file "{\"path\":\"$D/photo.png\"}" $S "$D" | python3 -c 'import json,sys;d=json.load(sys.stdin);print(("error: "+d["answer"][:200]) if d["is_error"] else "ok")' | clean)
  row $s "read_media_file 4 MiB .png" "-" "$a"
done

# 6. the Git server: made-up secrets in four remote forms (our lab of 20 Dec: 2026.12.18 hid all four)
REPO=$W/repo; git init -q "$REPO"; cd "$REPO"
git remote add helper      'ext::lab-helper --token LABSECRET1 %S repo'
git remote add helper-web  'ext::lab-helper --token LABSECRET2 https://host.example/repo'
git remote add no-scheme   '//lab:LABSECRET3@host.example/repo'
git remote add normal      'https://lab:LABSECRET4@host.example/repo'
printf 'mcp-server-git\ttools\tmade-up secrets in the answer\n' >"$OUT/git-remote.tsv"
for g in $GS; do
  r=$(ask git_remote "{\"repo_path\":\"$REPO\"}" uvx mcp-server-git==$g)
  l=$(echo "$r" | grep -o 'LABSECRET[0-9]' | sort -u | paste -sd' ')
  printf '%s\t%s\t%s\n' $g "$(echo "$r" | field tools)" "${l:-none}" | tee -a "$OUT/git-remote.tsv"
  echo "$r" | sed "s#$W#W#g" >"$OUT/raw/git-remote-$g.json"
done

for f in filesystem git-remote; do echo "## $f"; column -t -s$'\t' "$OUT/$f.tsv" | cut -c1-400; done
for s in $VS; do echo "=== typo start $s"; cat "$OUT/raw/typo-start-$s.txt" | cut -c1-300; done
diff "$OUT/raw/tools-2.6.0.txt" "$OUT/raw/tools-3.0.0.txt" >"$OUT/tools-diff.txt"; echo "=== tools diff"; cat "$OUT/tools-diff.txt"
grep -q "THE SERVER STOPPED" "$OUT/filesystem.tsv" && echo "(a row says THE SERVER STOPPED: see raw/typo-start-*)"
exit $fail
