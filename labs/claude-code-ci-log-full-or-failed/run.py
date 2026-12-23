#!/usr/bin/env python3
"""Each failed build twice per way: the whole --log-failed output, and only the 60 lines above the first error line. Fresh Claude Code session each time, no tools, same question. A script checks the answer."""
import json, os, pathlib, re, subprocess, sys, time
HERE = pathlib.Path(__file__).parent; OUT = pathlib.Path(sys.argv[1]); TRIES = int(os.environ.get("TRIES", "2")); MODEL = os.environ.get("MODEL", "claude-sonnet-5-6")
CUT = ["grep", "-B", "60", "-m", "1", r"##\[error\]"]          # the same as: ... | grep -B 60 -m 1 '##\[error\]'
Q = (HERE / "prompt.txt").read_text().strip(); rows = []; OUT.mkdir(parents=True, exist_ok=True)
for b in json.loads((HERE / "builds.json").read_text()):
    full = (HERE / "builds" / f"{b['name']}.log").read_bytes()
    cut = subprocess.run(CUT, input=full, capture_output=True).stdout
    for way, data in (("whole", full), ("cut", cut)):
        (OUT / f"{b['name']}.{way}.input.log").write_bytes(data)
        for t in range(1, TRIES + 1):
            env = {"PATH": os.environ["PATH"], "HOME": os.environ["CLAUDE_HOME"], "DISABLE_AUTOUPDATER": "1"}
            t0 = time.time()
            p = subprocess.run(["claude", "-p", Q, "--model", MODEL, "--output-format", "json", "--tools", "", "--strict-mcp-config", "--no-session-persistence", "--settings", os.environ["CLAUDE_SETTINGS"]],
                               input=data, env=env, cwd=os.environ["CLAUDE_HOME"], capture_output=True, timeout=600)
            secs = round(time.time() - t0, 1)
            try: res = json.loads(p.stdout)
            except ValueError: print("no answer:", p.stderr[-800:].decode(errors="replace"), flush=True); sys.exit(1)
            ans = res.get("result", "") or ""; (OUT / f"{b['name']}.{way}.try{t}.answer.md").write_text(ans)
            u = res.get("usage") or {}; inp = u.get("input_tokens", 0) + u.get("cache_creation_input_tokens", 0) + u.get("cache_read_input_tokens", 0)
            right = all(re.search(rx, ans, re.I) for rx in b["right_if_all"])
            row = dict(build=b["name"], way=way, attempt=t, log_bytes=len(data), log_lines=data.count(b"\n"), input_tokens=inp, output_tokens=u.get("output_tokens", 0),
                       cost_usd=round(res.get("total_cost_usd", 0), 4), seconds=secs, right_cause=right, model=",".join(res.get("modelUsage") or [MODEL]), ended=res.get("subtype"))
            rows.append(row); print(json.dumps(row), flush=True); print(ans, flush=True)
(OUT / "results.tsv").write_text("\t".join(rows[0]) + "\n" + "".join("\t".join(str(v) for v in r.values()) + "\n" for r in rows))
s = {}
for r in rows:
    k = s.setdefault((r["build"], r["way"]), dict(right=0, n=0, tokens=[], cost=0.0)); k["n"] += 1; k["right"] += r["right_cause"]; k["tokens"].append(r["input_tokens"]); k["cost"] += r["cost_usd"]
summary = "\n".join(f"{b}\t{w}\tright {v['right']}/{v['n']}\tinput tokens {min(v['tokens'])}-{max(v['tokens'])}\tcost ${v['cost']:.4f}" for (b, w), v in s.items())
(OUT / "summary.txt").write_text(summary + "\n"); print(summary, flush=True)
