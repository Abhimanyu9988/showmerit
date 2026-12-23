#!/usr/bin/env python3
"""Reads the requests one Claude Code run sent to the stand-in and writes what each Bash result added.
   count.py <case> <version> <folder with the requests> <evidence folder>
Only requests that carry the Bash tool count (the main conversation); the rest are side requests such as titles.
Characters are exact. Tokens are an estimate with OpenAI's o200k_base: Anthropic's own count needs an account."""
import glob, json, os, sys

import tiktoken

enc = tiktoken.get_encoding("o200k_base")
dump = lambda x: json.dumps(x, ensure_ascii=False)
tok = lambda s: len(enc.encode(s, disallowed_special=()))
TAG = "<system-reminder>"


def text_of(content):
    if isinstance(content, str):
        return content
    return "".join(b.get("text", "") for b in content if isinstance(b, dict) and b.get("type") == "text")


def blocks(req):
    """Every (message index, block) in the user messages, in order."""
    for i, m in enumerate(req["messages"]):
        if m["role"] != "user":
            continue
        c = m["content"]
        for b in ([{"type": "text", "text": c}] if isinstance(c, str) else c):
            yield i, b


def reminders(req):
    out = []
    for _, b in blocks(req):
        t = b.get("text", "") if b.get("type") == "text" else text_of(b.get("content", "")) if b.get("type") == "tool_result" else ""
        while TAG in t:
            t = t[t.index(TAG):]
            end = t.find("</system-reminder>")
            end = len(t) if end < 0 else end + len("</system-reminder>")
            out.append(t[:end])
            t = t[end:]
    return out


case, version, folder, ev = sys.argv[1:5]
files = sorted(glob.glob(folder + "/*.json"))
reqs = [json.load(open(f)) for f in files]
main = [(f, r) for f, r in zip(files, reqs) if any(t.get("name") == "Bash" for t in r.get("tools", []))]
other = len(reqs) - len(main)
if not main:
    print(f"{case}\tNO REQUEST")
    sys.exit(1)

new = not os.path.exists(f"{ev}/requests.tsv")
rq = open(f"{ev}/requests.tsv", "a")
rs = open(f"{ev}/results.tsv", "a")
rj = open(f"{ev}/results-text.jsonl", "a")
rm = open(f"{ev}/reminders.txt", "a")
if new:
    rq.write("case\tversion\trequest\tbytes\tmessages: characters\tgrowth since the request before\tBash results in it\t"
             "their characters\tnew reminder blocks\ttheir characters\ttokens of the whole request (estimate)\n")
    rs.write("case\tversion\tstep\tcommand\tcharacters of the result sent to the model\tis_error\treminder blocks inside the result\n")

seen_rem, seen_ids, prev, steps = set(), set(), None, {}
for n, (f, r) in enumerate(main, 1):
    for m in r["messages"]:
        if m["role"] == "assistant" and isinstance(m["content"], list):
            for b in m["content"]:
                if b.get("type") == "tool_use":
                    steps[b["id"]] = b
    raw = os.path.getsize(f)
    msgs = len(dump(r["messages"]))
    fresh = []
    for _, b in blocks(r):
        if b.get("type") == "tool_result" and b["tool_use_id"] not in seen_ids:
            seen_ids.add(b["tool_use_id"])
            fresh.append(b)
    rem = [x for x in reminders(r) if x not in seen_rem]
    seen_rem.update(rem)
    for x in rem:
        rm.write(f"===== {case} ({version}), request {n}, {len(x)} characters\n{x}\n")
    for b in fresh:
        t = text_of(b.get("content", ""))
        u = steps.get(b["tool_use_id"], {})
        cmd = u.get("input", {}).get("command", u.get("name", "?"))
        rs.write(f"{case}\t{version}\t{b['tool_use_id'].rsplit('_', 1)[-1]}\t{cmd}\t{len(t)}\t{bool(b.get('is_error'))}\t{t.count(TAG)}\n")
        rj.write(dump({"case": case, "version": version, "command": cmd, "characters": len(t), "first 400": t[:400], "last 400": t[-400:]}) + "\n")
    all_text = "\n".join([dump(r.get("system", "")), dump(r.get("tools", [])), dump(r["messages"])])
    rq.write(f"{case}\t{version}\t{n}\t{raw}\t{msgs}\t{'' if prev is None else msgs - prev}\t{len(fresh)}\t"
             f"{sum(len(text_of(b.get('content', ''))) for b in fresh)}\t{len(rem)}\t{sum(map(len, rem))}\t{tok(all_text)}\n")
    prev = msgs
print(f"{case}\t{version}\t{len(main)} main requests, {other} other, {len(seen_ids)} Bash results, {len(seen_rem)} reminder blocks")
