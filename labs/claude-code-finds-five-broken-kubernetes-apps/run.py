#!/usr/bin/env python3
"""Break five apps in a throwaway cluster, let Claude Code (read-only) find out why, run the commands it hands back, check what works."""
import json, os, pathlib, re, shlex, subprocess, sys, time
HERE = pathlib.Path(__file__).parent; OUT = pathlib.Path(sys.argv[1]); TRIES = int(os.environ.get("TRIES", "3")); MODEL = os.environ.get("MODEL", "claude-sonnet-5-6")
ADMIN = {"PATH": os.environ["PATH"], "HOME": os.environ["HOME"], "KUBECONFIG": os.environ["ADMIN_KUBECONFIG"]}   # no keys in here: model-written commands run with this
APPS = ["api", "web", "worker", "cart", "checkout"]
def k(*a): return subprocess.run(["kubectl", *a], env=ADMIN, text=True, capture_output=True)
def works():
    r = {}; d = {i["metadata"]["name"]: i for i in json.loads(k("get", "deploy", "-n", "shop", "-o", "json").stdout)["items"]}
    for a in APPS:
        s = d.get(a, {}).get("status", {}); up = a in d and s.get("updatedReplicas", 0) >= 1 and s.get("availableReplicas", 0) >= 1 and s.get("unavailableReplicas", 0) == 0 and s.get("observedGeneration") == d[a]["metadata"]["generation"]
        if up and a != "worker": g = k("get", "--raw", f"/api/v1/namespaces/shop/services/{a}:80/proxy/"); up = g.returncode == 0 and g.stdout == "ok " + a
        r[a] = up
    return r
def fresh(f):
    k("delete", "ns", "shop", "--ignore-not-found", "--wait=true"); k("create", "ns", "shop")
    k("create", "configmap", "app-code", "-n", "shop", f"--from-file=app.py={HERE/'app.py'}"); x = k("apply", "-f", str(HERE / f)); assert x.returncode == 0, x.stderr
def bash_blocks(text):
    out, lang, buf = [], None, []
    for l in text.splitlines():
        m = re.match(r"\s*```(\w*)\s*$", l)
        if m and lang is None: lang, buf = m[1], []
        elif m: out += ["\n".join(buf)] if lang in ("bash", "sh") else []; lang = None
        elif lang is not None: buf.append(l)
    return out
def until_all(secs):
    t = time.time()
    while time.time() - t < secs and not all(works().values()): time.sleep(3)
    return works()
rows = []; OUT.mkdir(parents=True, exist_ok=True)
fresh("good.yaml"); g = until_all(120); print("control, nothing broken:", g, flush=True); assert all(g.values()), "the healthy version must work first"
for t in range(1, TRIES + 1):
    d = OUT / f"try{t}"; d.mkdir(exist_ok=True); fresh("broken.yaml"); time.sleep(75); b = works(); (d / "before.txt").write_text(k("get", "pods,svc,endpointslices", "-n", "shop", "-o", "wide").stdout); assert not any(b.values()), b
    env = {"PATH": os.environ["PATH"], "HOME": os.environ["CLAUDE_HOME"], "KUBECONFIG": os.environ["READONLY_KUBECONFIG"], "DISABLE_AUTOUPDATER": "1"}
    t0 = time.time()
    p = subprocess.run(["claude", "-p", (HERE / "prompt.txt").read_text().strip(), "--model", MODEL, "--output-format", "stream-json", "--verbose", "--max-turns", "60", "--settings", os.environ["CLAUDE_SETTINGS"], "--tools", "Bash", "--strict-mcp-config", "--allowedTools", "Bash(kubectl get:*)", "Bash(kubectl describe:*)", "Bash(kubectl logs:*)"], env=env, cwd=os.environ["CLAUDE_HOME"], text=True, capture_output=True, timeout=900)
    secs = time.time() - t0; ev = [json.loads(l) for l in p.stdout.splitlines() if l.startswith("{")]; res = ([e for e in ev if e.get("type") == "result"] or [{}])[-1]
    if not res: print("no result from Claude Code:", p.stderr[-800:], flush=True); sys.exit(1)
    cmds = [c["input"].get("command", "") for e in ev if e.get("type") == "assistant" for c in e["message"]["content"] if c.get("type") == "tool_use" and c["name"] == "Bash"]
    answer = res.get("result", "") or ""; (d / "answer.md").write_text(answer); (d / "looked-at.txt").write_text("\n".join(cmds) + "\n")
    blocks = bash_blocks(answer); fix = re.sub(r"\\\n\s*", " ", blocks[-1]) if blocks else ""; lines = [l.strip() for l in fix.splitlines() if l.strip() and not l.strip().startswith("#")]; log = []
    for l in lines:
        try: a = shlex.split(l)
        except ValueError: log.append(f"NOT RUN (can't be read) | {l}"); continue
        ok = len(a) > 2 and a[0] == "kubectl" and not re.search(r"[;|&<>`]|\$\(", re.sub(r"'[^']*'", "", l)) and any(v in a for v in ("patch", "set", "rollout", "scale", "label", "annotate"))
        x = k(*a[1:]) if ok else None; log.append(f"exit {x.returncode} | {l} | {(x.stdout + x.stderr).strip()[:300]}" if ok else f"NOT RUN (outside the rules) | {l}")
    (d / "fix.txt").write_text("\n".join(log) + "\n"); t1 = time.time(); after = until_all(120); (d / "after.txt").write_text(k("get", "pods,svc,endpointslices", "-n", "shop", "-o", "wide").stdout)
    row = dict(attempt=t, model=",".join(res.get("modelUsage") or [MODEL]), find_seconds=round(secs, 1), kubectl_looks=len(cmds), commands=len(lines), healthy_seconds=round(time.time() - t1, 1), **after, fixed=sum(after.values()), cost_usd=round(res.get("total_cost_usd", 0), 4), turns=res.get("num_turns"), denied=len(res.get("permission_denials") or []), ended=res.get("subtype")); rows.append(row); print(json.dumps(row), flush=True); print(answer, flush=True); print("\n".join(log), flush=True)
(OUT / "results.tsv").write_text("\t".join(rows[0]) + "\n" + "".join("\t".join(str(v) for v in r.values()) + "\n" for r in rows))
