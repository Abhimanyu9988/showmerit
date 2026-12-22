#!/usr/bin/env python3
"""Counts what the model has to read in the requests Claude Code sent. One line per case.
A definition marked defer_loading isn't read by the model until a tool_reference names it, so it counts only from then on.
Characters are exact. Tokens are an estimate with OpenAI's o200k_base: Anthropic's own count needs an account."""
import glob, json, os, sys

import tiktoken

enc = tiktoken.get_encoding("o200k_base")
dump = lambda x: json.dumps(x, ensure_ascii=False)
tok = lambda s: len(enc.encode(s, disallowed_special=()))


def read(path):
    r = json.load(open(path))
    tools, text = r.get("tools", []), dump(r["messages"])
    used = {b["tool_name"] for m in r["messages"] if isinstance(m["content"], list) for b in m["content"] if b.get("type") == "tool_result"
            for b in (b["content"] if isinstance(b["content"], list) else []) if b.get("type") == "tool_reference"}
    mcp = [t for t in tools if t["name"].startswith("mcp__")]
    inside = [t for t in tools if not t.get("defer_loading") or t["name"] in used]
    own = [t for t in inside if t not in mcp]
    all_text = "\n".join([dump(r.get("system", "")), dump(inside), text])
    return {"chars": len(all_text), "tokens": tok(all_text), "own_tools": len(own), "own_chars": len(dump(own)),
            "mcp_tools": sum(t in inside for t in mcp), "mcp_chars": sum(len(dump(t)) for t in mcp if t in inside),
            "names": len({w for w in text.replace("\\n", "\n").split("\n") if w.startswith("mcp__")}),
            "main": any(t["name"] == "Bash" for t in tools)}


case, folder, out = sys.argv[1:4]
files = sorted(glob.glob(folder + "/*.json"))
refused = [f for f in files if "refused" in f]
rows = [r for r in (read(f) for f in files if f not in refused) if r["main"]]
other = len(files) - len(refused) - len(rows)
if not rows:
    print(f"{case}\tNO REQUEST")
    sys.exit(1)
f = rows[0]
line = [case, f["chars"], f["tokens"], f["own_tools"], f["own_chars"], f["mcp_tools"], f["mcp_chars"], f["names"], len(rows), len(refused), other,
        sum(r["chars"] for r in rows), sum(r["tokens"] for r in rows)]
new = not os.path.exists(out)
with open(out, "a") as o:
    if new:
        o.write("case\tfirst message: characters\ttokens (estimate)\tClaude Code's own tools\ttheir characters\tMCP tools written out\ttheir characters"
                "\tMCP tools by name only\trequests\trefused by the gateway\tother requests\tall requests: characters\ttokens (estimate)\n")
    o.write("\t".join(map(str, line)) + "\n")
print("\t".join(map(str, line)))
