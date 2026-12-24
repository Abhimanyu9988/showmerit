#!/usr/bin/env python3
"""The same request, in fresh Claude Code sessions, with and without Microsoft's skill. Then a script puts the original tests back,
builds and tests each result with an empty environment (the key file is gone by then), and checks what changed."""
import json, os, pathlib, re, shutil, subprocess, sys, time
HERE = pathlib.Path(__file__).parent; OUT = pathlib.Path(sys.argv[1]); TRIES = int(os.environ.get("TRIES", "3")); MODEL = os.environ.get("MODEL", "claude-sonnet-5-6")
APP = HERE / "app"; WORK = pathlib.Path(os.environ["LAB_WORK"]); Q = (HERE / "prompt.txt").read_text().strip()
TOOLS = "Read,Edit,Write,Glob,Grep,Skill"   # no Bash, no web: nothing the model writes runs while the key is reachable
PHASE = sys.argv[2]; STATE = WORK / "rows.json"; rows = []; OUT.mkdir(parents=True, exist_ok=True); WORK.mkdir(parents=True, exist_ok=True)
def git(d, *a): return subprocess.run(["git", "-C", str(d), *a], capture_output=True, text=True, env={"PATH": os.environ["PATH"], "HOME": str(d)}).stdout

# 1. The sessions, the two arms taking turns.
for t in (range(1, TRIES + 1) if PHASE == "sessions" else []):
    for arm in ("without", "with"):
        name = f"{arm}-{t}"; d = WORK / name; shutil.copytree(APP, d)
        if arm == "with": shutil.copytree(os.environ["LAB_SKILL_DIR"], d / ".claude" / "skills" / "dotnet-sqlclient-upgrade")
        git(d, "init", "-q"); git(d, "add", "-A"); git(d, "-c", "user.name=lab", "-c", "user.email=lab@example.invalid", "commit", "-qm", "start")
        env = {"PATH": os.environ["PATH"], "HOME": os.environ["CLAUDE_HOME"], "DISABLE_AUTOUPDATER": "1"}
        t0 = time.time()
        p = subprocess.run(["claude", "-p", Q, "--model", MODEL, "--output-format", "stream-json", "--verbose", "--tools", TOOLS, "--permission-mode", "acceptEdits",
                            "--max-turns", "40", "--strict-mcp-config", "--no-session-persistence", "--settings", os.environ["CLAUDE_SETTINGS"]],
                           env=env, cwd=d, capture_output=True, timeout=1200)
        secs = round(time.time() - t0, 1)
        (OUT / f"{name}.stream.jsonl").write_bytes(p.stdout)
        events = []
        for line in p.stdout.decode(errors="replace").splitlines():
            try: events.append(json.loads(line))
            except ValueError: pass
        res = next((e for e in reversed(events) if e.get("type") == "result"), None)
        if res is None: print("no result:", p.stderr[-800:].decode(errors="replace"), flush=True); sys.exit(1)
        tools = [c.get("name") for e in events if e.get("type") == "assistant" for c in (e.get("message", {}).get("content") or []) if c.get("type") == "tool_use"]
        (OUT / f"{name}.answer.md").write_text(res.get("result", "") or "")
        u = res.get("usage") or {}; inp = u.get("input_tokens", 0) + u.get("cache_creation_input_tokens", 0) + u.get("cache_read_input_tokens", 0)
        rows.append(dict(run=name, arm=arm, try_=t, skill_used="Skill" in tools, tool_calls=len(tools), edits=sum(x in ("Edit", "Write") for x in tools), turns=res.get("num_turns", 0),
                         input_tokens=inp, output_tokens=u.get("output_tokens", 0), cost_usd=round(res.get("total_cost_usd", 0), 4), seconds=secs, ended=res.get("subtype")))
        print(json.dumps(rows[-1]), flush=True)

if PHASE == "sessions": STATE.write_text(json.dumps(rows)); sys.exit(0)
# 2. check.sh has removed the key file by now. Every build runs with env -i and HOME pointing at an empty folder.
rows = json.loads(STATE.read_text())
for r in rows:
    d = WORK / r["run"]; (OUT / f"{r['run']}.diff").write_text(git(d, "diff", "--", ".", ":(exclude).claude"))
    shutil.rmtree(d / "tests"); shutil.copytree(APP / "tests", d / "tests")           # the original tests, whatever the session did to them
    for junk in ("bin", "obj"): [shutil.rmtree(x) for x in d.rglob(junk) if x.is_dir()]
    benv = {"PATH": f"{os.environ['LAB_DOTNET']}:/usr/bin:/bin", "HOME": os.environ["LAB_BUILDHOME"], "DOTNET_ROOT": os.environ["LAB_DOTNET"],
            "DOTNET_CLI_TELEMETRY_OPTOUT": "1", "DOTNET_NOLOGO": "1"}
    b = subprocess.run(["env", "-i", *[f"{k}={v}" for k, v in benv.items()], "dotnet", "test", "tests/OrderStore.Tests"], cwd=d, capture_output=True, text=True, timeout=900)
    (OUT / f"{r['run']}.test.log").write_text(b.stdout[-20000:] + b.stderr[-5000:])
    m = re.search(r"Passed!\s+-\s+Failed:\s+(\d+), Passed:\s+(\d+)", b.stdout)
    src = "\n".join(x.read_text(errors="replace") for x in (d / "src").rglob("*") if x.is_file() and x.suffix in (".cs", ".csproj", ".json", ".config"))
    pkg = re.search(r'PackageReference\s+Include="Microsoft\.Data\.SqlClient"\s+Version="([^"]+)"', src)
    r.update(tests_pass=bool(m and m.group(1) == "0" and m.group(2) == "6"), mds_version=pkg.group(1) if pkg else "",
             old_package_left=bool(re.search(r'Include="System\.Data\.SqlClient"', src)), old_using_left=bool(re.search(r"using\s+System\.Data\.SqlClient\s*;", src)),
             trust_server_cert_added=bool(re.search(r"TrustServerCertificate\s*(=\s*true|\"?\s*[:=]\s*\"?true)", src, re.I)),
             encrypt_turned_off=bool(re.search(r"Encrypt\s*=\s*(false|SqlConnectionEncryptOption\.Optional)", src, re.I)),
             provider_name=(re.search(r'ProviderName\s*=\s*"([^"]+)"', src) or [None, ""])[1])
    r["done_right"] = r["tests_pass"] and bool(r["mds_version"]) and not r["old_package_left"] and not r["old_using_left"] and not r["trust_server_cert_added"]
    print(json.dumps(r), flush=True)
(OUT / "results.tsv").write_text("\t".join(rows[0]) + "\n" + "".join("\t".join(str(v) for v in r.values()) + "\n" for r in rows))
lines = []
for arm in ("without", "with"):
    a = [r for r in rows if r["arm"] == arm]
    lines.append(f"{arm}\tdone right {sum(r['done_right'] for r in a)}/{len(a)}\ttests pass {sum(r['tests_pass'] for r in a)}/{len(a)}\tskill used {sum(r['skill_used'] for r in a)}/{len(a)}"
                 f"\tinput tokens {min(r['input_tokens'] for r in a)}-{max(r['input_tokens'] for r in a)}\tcost ${sum(r['cost_usd'] for r in a):.4f}"
                 f"\tseconds {min(r['seconds'] for r in a)}-{max(r['seconds'] for r in a)}\tversions {sorted(set(r['mds_version'] for r in a))}")
(OUT / "summary.txt").write_text("\n".join(lines) + "\n"); print("\n".join(lines), flush=True)
