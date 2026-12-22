import os, re, json, mmap, subprocess, urllib.request, tempfile, shutil, struct, hashlib, datetime, glob
OUT = os.environ['OUT']; TOK = os.environ.get('GH_TOKEN', '')
log = open(f'{OUT}/log.txt', 'w')
def say(*a): print(*a, flush=True); print(*a, file=log, flush=True)
def req(url, api=False):
    h = {'User-Agent': 'desktop-version-check'}
    if api and TOK: h['Authorization'] = 'Bearer ' + TOK
    return urllib.request.urlopen(urllib.request.Request(url, headers=h), timeout=90)
def text(url, api=False):
    try: return req(url, api).read().decode('utf8', 'replace')
    except Exception as e: say('  no answer:', url, e); return ''
def js(url, api=False):
    t = text(url, api)
    try: return json.loads(t)
    except Exception: return {}
def write(name, rows):
    with open(f'{OUT}/{name}', 'w') as f:
        for r in rows: f.write('\t'.join(str(x) for x in r) + '\n')
    say('\n== ' + name); [say('\t'.join(str(x) for x in r)) for r in rows]
def fetch(url, path):
    with req(url) as r, open(path, 'wb') as f:
        shutil.copyfileobj(r, f, 1 << 20); return r.geturl(), r.headers.get('Last-Modified', '')
def sh(*c, **k): return subprocess.run(c, capture_output=True, text=True, errors='replace', timeout=600, **k)
def unpack(p, d):
    b = open(p, 'rb').read(16)
    if b[:7] == b'!<arch>': sh('dpkg-deb', '-x', p, d)
    elif b[:2] == b'\x1f\x8b' or b[:6] == b'\xfd7zXZ\0' or b[:4] == b'\x28\xb5\x2f\xfd': sh('tar', 'xf', p, '-C', d)
    elif b[:2] == b'PK': sh('unzip', '-q', '-o', p, '-d', d)
    elif b[:4] == b'\x7fELF': os.chmod(p, 0o755); sh(p, '--appimage-extract', cwd=d)
    else: sh('7z', 'x', '-y', '-o' + d, p)
def build_id(path):
    'ELF build id, or the Mach-O UUIDs: the same id means the same build'
    b = open(path, 'rb').read(4)
    if b == b'\x7fELF':
        m = re.search(r'Build ID: (\w+)', sh('readelf', '-n', path).stdout); return m.group(1) if m else ''
    with open(path, 'rb') as f: d = mmap.mmap(f.fileno(), 0, access=mmap.ACCESS_READ)
    offs = [0]
    if b == b'\xca\xfe\xba\xbe':
        n = struct.unpack('>I', d[4:8])[0]; offs = [struct.unpack('>I', d[8+20*i+8:8+20*i+12])[0] for i in range(n)]
    ids = []
    for o in offs:
        if d[o:o+4] != b'\xcf\xfa\xed\xfe': continue
        n = struct.unpack('<I', d[o+16:o+20])[0]; p = o + 32
        for _ in range(n):
            c, s = struct.unpack('<II', d[p:p+8])
            if c == 0x1b: ids.append(d[p+8:p+24].hex())
            p += s
    return '+'.join(ids)
def scan(d):
    'find the Electron binary in an unpacked app and read the versions in it'
    best = None
    for r, _, fs in os.walk(d):
        for f in fs:
            p = os.path.join(r, f)
            if os.path.islink(p) or not os.path.isfile(p) or os.path.getsize(p) < 40 << 20: continue
            with open(p, 'rb') as fh:
                if fh.read(4) not in (b'\x7fELF', b'\xca\xfe\xba\xbe', b'\xcf\xfa\xed\xfe', b'MZ\x90\0', b'MZx\0'): continue
                m = mmap.mmap(fh.fileno(), 0, access=mmap.ACCESS_READ)
                el = {x.decode() for x in re.findall(rb'Electron/(\d+\.\d+\.\d+[\w.+-]*)', m)}
                v8 = {x.decode() for x in re.findall(rb'(?<![\d.])(\d+\.\d+\.\d+(?:\.\d+)?-electron\.\d+)', m)}
                ch = {x.decode() for x in re.findall(rb'Chrome/(\d+\.\d+\.\d+\.\d+)', m)}
            if el or v8:
                if not best or os.path.getsize(p) > best['size']:
                    best = dict(path=p, size=os.path.getsize(p), el=' '.join(sorted(el)), v8=' '.join(sorted(v8)), ch=' '.join(sorted(ch)), id=build_id(p))
    if not best: return None
    if open(best['path'], 'rb').read(4) == b'\x7fELF':
        os.chmod(best['path'], 0o755)
        try:
            r = sh(best['path'], '-p', 'JSON.stringify(process.versions)', env={'ELECTRON_RUN_AS_NODE': '1', 'PATH': '/usr/bin:/bin', 'HOME': '/tmp'})
            l = [x for x in r.stdout.splitlines() if x.startswith('{')]
            if l: best['run'] = json.loads(l[-1])
        except Exception as e: say('  did not answer as node:', e)
    return best
def look(name, url):
    t = tempfile.mkdtemp(); p, d = t + '/pkg', t + '/x'; os.mkdir(d); say(f'\n-- {name}: {url}')
    try:
        final, mod = fetch(url, p); h = hashlib.sha256(open(p, 'rb').read()).hexdigest(); unpack(p, d); r = scan(d)
        if not r:
            # a package inside the package (AppImage in a zip, tar in a deb)
            for q in sorted(glob.glob(d + '/**/*', recursive=True), key=lambda x: -os.path.getsize(x) if os.path.isfile(x) else 0)[:1]:
                if os.path.isfile(q): os.mkdir(t + '/y'); unpack(q, t + '/y'); r = scan(t + '/y')
        say('  from', final.split('?')[0], '| last modified', mod, '| sha256', h, '|', {k: v for k, v in (r or {}).items() if k != 'path'})
        if r: r.update(url=final.split('?')[0], mod=mod, sha=h)
        return r
    except Exception as e: say('  failed:', repr(e)); return None
    finally: shutil.rmtree(t, ignore_errors=True)

say('start', datetime.datetime.now(datetime.timezone.utc).strftime('%F %T UTC'))
def latest(repo, pat, tag=None):
    rel = js(f'https://api.github.com/repos/{repo}/releases?per_page=60', True)
    for r in rel if isinstance(rel, list) else []:
        if r.get('prerelease') or r.get('draft') or (tag and not re.match(tag, r['tag_name'])): continue
        for a in r['assets']:
            if re.search(pat, a['name']): return r['tag_name'], a['browser_download_url']
    return '', ''

# 1. Electron itself: which releases carry the V8 patch, and do the release notes say so?
PATCH = 'c00d450dc609'; EV = ['45.8.1', '45.8.2', '44.13.2', '44.13.3', '43.10.0', '43.10.1']
idx = js('https://releases.electronjs.org/releases.json'); idx = idx if isinstance(idx, list) else []
byv = {r['version']: r for r in idx}
new = {}
for r in idx:
    if re.fullmatch(r'\d+\.\d+\.\d+', r['version']): new.setdefault(int(r['version'].split('.')[0]), r['version'])
EV += [v for k, v in sorted(new.items(), reverse=True) if k >= 40 and v not in EV]
def patched(v):
    t = text(f'https://raw.githubusercontent.com/electron/electron/v{v}/patches/v8/.patches')
    return ('yes' if PATCH in t else 'no') if t else '?'
rows = [('electron', 'released', 'V8', 'Chrome', 'V8 patch c00d450dc609 in the tag', 'release notes name JSON, V8 or the CVE')]
pc = {}
for v in EV:
    n = js(f'https://api.github.com/repos/electron/electron/releases/tags/v{v}', True); b = n.get('body') or ''
    open(f'{OUT}/electron-notes-{v}.md', 'w').write(b)
    i = byv.get(v, {}); pc[v] = patched(v)
    rows.append((v, (n.get('published_at') or '?'), i.get('v8', '?'), i.get('chrome', '?'), pc[v], 'yes' if re.search(r'json|143945|c00d450|\bv8\b', b, re.I) else 'no'))
write('electron.tsv', rows)

# 2. VS Code's own build: everything that changed in the source between the two versions
c = js('https://api.github.com/repos/microsoft/vscode/compare/1.151.0...1.151.1', True)
with open(f'{OUT}/vscode-1.151.0-to-1.151.1.txt', 'w') as f:
    for k in c.get('commits', []): f.write('commit ' + k['sha'][:12] + ' ' + k['commit']['message'].splitlines()[0] + '\n')
    for k in c.get('files', []): f.write('\nfile ' + k['filename'] + '\n' + (k.get('patch') or '')[:3000] + '\n')
n = js('https://api.github.com/repos/microsoft/vscode/releases/tags/1.151.1', True)
with open(f'{OUT}/vscode-notes-1.151.1.md', 'w') as f: f.write(f"{n.get('published_at')}\n{n.get('body') or ''}\n")

# 2b. is the version we read really the newest release? The last five of each, drafts and previews marked
rows = [('repository', 'newest releases')]
for repo in ['VSCodium/vscodium', 'obsidianmd/obsidian-releases', 'laurent22/joplin', 'signalapp/Signal-Desktop', 'bitwarden/clients']:
    rel = js(f'https://api.github.com/repos/{repo}/releases?per_page=60', True); rel = rel if isinstance(rel, list) else []
    if 'bitwarden' in repo: rel = [r for r in rel if r['tag_name'].startswith('desktop')]
    rows.append((repo, ', '.join(f"{r['tag_name']} {r['published_at'][:10]}{' (preview)' if r['prerelease'] else ''} {len(r['assets'])} files" for r in rel[:5])))
write('newest.tsv', rows)

# 3. the apps, each from its maker's own address
A = []
for v in ['1.151.0', 'latest']: A.append((f'VS Code {v}', f'https://update.code.visualstudio.com/{v}/linux-x64/stable'))
t, u = latest('VSCodium/vscodium', r'^VSCodium-linux-x64-.*\.tar\.gz$'); A.append((f'VSCodium {t}', u))
c = js('https://www.cursor.com/api/download?platform=linux-x64&releaseTrack=stable'); A.append((f"Cursor {c.get('version','')}", c.get('debUrl') or c.get('downloadUrl', '')))
w = js('https://windsurf-stable.codeium.com/api/update/linux-x64/stable/latest'); A.append((f"Windsurf {w.get('windsurfVersion') or w.get('productVersion','')}", w.get('url', '')))
s = text('https://updates.signal.org/desktop/apt/dists/xenial/main/binary-amd64/Packages')
deb = []
for para in s.split('\n\n'):
    f = dict(l.split(': ', 1) for l in para.splitlines() if ': ' in l and not l.startswith(' '))
    if f.get('Package') == 'signal-desktop': deb.append((f['Version'], f['Filename']))
if deb:
    deb.sort(key=lambda x: [int(y) for y in re.findall(r'\d+', x[0])]); A.append((f'Signal {deb[-1][0]}', 'https://updates.signal.org/desktop/apt/' + deb[-1][1]))
else: A.append(('Signal', ''))
t, u = latest('obsidianmd/obsidian-releases', r'_amd64\.deb$'); A.append((f'Obsidian {t}', u))
t, u = latest('bitwarden/clients', r'amd64\.deb$', r'desktop-v'); A.append((f'Bitwarden {t}', u))
t, u = latest('laurent22/joplin', r'^Joplin-[\d.]+\.AppImage$'); A.append((f'Joplin {t}', u))
A += [('Postman', 'https://dl.pstmn.io/download/latest/linux64'), ('1Password', 'https://downloads.1password.com/linux/tar/stable/x86_64/1password-latest.tar.gz'),
      ('GitHub Desktop (Mac)', 'https://central.github.com/deployments/desktop/desktop/latest/darwin-arm64'),
      ('Docker Desktop', 'https://desktop.docker.com/linux/main/amd64/docker-desktop-amd64.deb'),
      ('Notion (Mac)', 'https://www.notion.so/desktop/mac-universal/download'), ('Figma (Mac)', 'https://desktop.figma.com/mac-arm/Figma.zip')]
got = []
for n, u in A:
    r = look(n, u) if u else None
    if not u: say(f'\n-- {n}: no address found')
    got.append((n, r))

# 4. is an app's Electron the official build? Same build id as the file in Electron's own release
off = {}
def official(v, r):
    mac = len(r['id']) != 40 and len(r['id']) != 16
    for a in (['darwin-arm64', 'darwin-x64'] if mac else ['linux-x64']):
        if (v, a) not in off:
            x = look(f'electron {v} {a}', f'https://github.com/electron/electron/releases/download/v{v}/electron-v{v}-{a}.zip'); off[v, a] = x['id'] if x else ''
    ids = [off[k] for k in off if k[0] == v and off[k]]
    return 'official build' if ids and any(i in r['id'].split('+') for i in ids) else ('own build' if ids else '?')
rows = [('app', 'Electron', 'V8', 'Chrome', 'Node', 'microsoft-build', 'whose build', 'V8 patch in that Electron tag', 'package sha256 (first 16)')]
files = [('app', 'address', 'last modified')]
v8s = set()
for n, r in got:
    if not r: rows.append((n, 'not read')); continue
    run = r.get('run', {}); e = run.get('electron') or r['el'] or '?'; v = run.get('v8') or r['v8'] or '?'
    m = re.match(r'\d+\.\d+\.\d+$', e); who = official(e, r) if m else '?'
    if m and e not in pc: pc[e] = patched(e)
    rows.append((n, e, v, run.get('chrome') or r['ch'], run.get('node', '-'), run.get('microsoft-build', '-'), who, pc.get(e, '?'), r['sha'][:16])); files.append((n, r['url'], r['mod']))
    v8s.add(v.split('-')[0])
write('apps.tsv', rows); write('files.tsv', files)

# 5. is the old parser code in those V8 versions at all? (Electron 42 and older)
rows = [('source', 'json-parser.h has JsonContinuations (the fix)', 'parser lines about continuations and handle scopes (hash)')]
src = [('node v24.24.0', 'nodejs/node/v24.24.0/deps/v8'), ('node v26.15.0', 'nodejs/node/v26.15.0/deps/v8'), ('node v26.15.1', 'nodejs/node/v26.15.1/deps/v8')]
v8s |= {byv[v]['v8'].split('-')[0] for v in EV if v in byv and byv[v].get('v8')}
src += [(f'v8 {x}', f'v8/v8/{x}') for x in sorted(v8s, key=lambda x: [int(y) for y in re.findall(r'\d+', x)]) if x.count('.') >= 2]
for n, p in src:
    h = text(f'https://raw.githubusercontent.com/{p}/src/json/json-parser.h'); c = text(f'https://raw.githubusercontent.com/{p}/src/json/json-parser.cc')
    k = [l.strip() for l in (h + c).splitlines() if re.search(r'cont_stack|JsonContinuation|HandleScope', l)]
    open(f"{OUT}/parser-{n.replace(' ', '-')}.txt", 'w').write('\n'.join(k) + '\n')
    rows.append((n, ('yes' if 'JsonContinuations' in h + c else 'no') if h and c else '?', hashlib.sha256('\n'.join(k).encode()).hexdigest()[:10] + f' ({len(k)} lines)'))
write('v8-source.tsv', rows)
say('end', datetime.datetime.now(datetime.timezone.utc).strftime('%F %T UTC'))
