#!/usr/bin/env python3
"""One line per case: what the first real request carried. Characters are exact."""
import glob, json, os, sys
case, folder, code, out = sys.argv[1:5]
files = sorted(glob.glob(folder + "/*.json"))
rows = []
for f in files:
    r = json.load(open(f)); tools = r.get("tools", [])
    if not any(t["name"] == "Bash" for t in tools) or "refused" in f: continue
    mcp = [t for t in tools if t["name"].startswith("mcp__")]
    beta = open(f[:-5] + ".beta").read().replace(" ", "").split(",")
    rows.append((len(json.dumps([t for t in tools if not t.get("defer_loading")])), sum(not t.get("defer_loading") for t in mcp),
                 sum(bool(t.get("defer_loading")) for t in tools), any(t["name"] == "ToolSearch" for t in tools), beta))
refused = sum("refused" in f for f in files)
if not rows:
    line = [case, code, "no accepted request", "", "", "", 0, refused, ""]
else:
    a = rows[0]
    line = [case, code, a[0], a[1], a[2], a[3], len(rows), refused, " ".join(sorted(a[4]))]
new = not os.path.exists(out)
with open(out, "a") as o:
    if new: o.write("case\texit\ttool definitions read up front (characters)\tMCP tools up front\tmarked defer_loading\tToolSearch offered\trequests\trefused\tanthropic-beta\n")
    o.write("\t".join(map(str, line)) + "\n")
print("\t".join(map(str, line)))
