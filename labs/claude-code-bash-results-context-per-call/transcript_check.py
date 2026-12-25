#!/usr/bin/env python3
"""Run this on your own machine before and after an update: it reads the transcripts Claude Code keeps and prints, per
Claude Code version, how big Bash results were and how fast the context grew per call. No network, no key, Python 3 only.

    python3 transcript_check.py                 # reads ~/.claude/projects
    python3 transcript_check.py <folder> ...    # or the folders you name

"Bash result" is the text Claude Code sent back to the model for a Bash call, in characters.
"Growth per call" is how much the context of one model call is bigger than the call before it in the same session:
input_tokens + cache_read_input_tokens + cache_creation_input_tokens, as the API reported it to Claude Code."""
import glob, json, os, statistics, sys
from collections import defaultdict


def text_of(content):
    if isinstance(content, str):
        return content
    return "".join(b.get("text", "") for b in content or [] if isinstance(b, dict) and b.get("type") == "text")


def median(xs):
    return int(statistics.median(xs)) if xs else "-"


folders = sys.argv[1:] or [os.path.expanduser("~/.claude/projects")]
files = sorted({f for d in folders for f in glob.glob(os.path.join(d, "**", "*.jsonl"), recursive=True)})
bash, growth, calls, sessions = defaultdict(list), defaultdict(list), defaultdict(int), defaultdict(set)
for path in files:
    names, last, seen = {}, None, set()
    for line in open(path, encoding="utf-8", errors="replace"):
        try:
            e = json.loads(line)
        except ValueError:
            continue
        v, m = e.get("version"), e.get("message")
        if not v or not isinstance(m, dict) or not isinstance(m.get("content"), list):
            continue
        if e.get("type") == "assistant":
            for b in m["content"]:
                if b.get("type") == "tool_use":
                    names[b["id"]] = b.get("name")
            u, mid = m.get("usage") or {}, m.get("id")
            if u and mid not in seen:  # one model call can be written as several lines
                seen.add(mid)
                ctx = sum(u.get(k) or 0 for k in ("input_tokens", "cache_read_input_tokens", "cache_creation_input_tokens"))
                if last is not None and ctx >= last[1] and last[0] == v:
                    growth[v].append(ctx - last[1])
                last = (v, ctx)
                calls[v] += 1
                sessions[v].add(path)
        elif e.get("type") == "user":
            for b in m["content"]:
                if b.get("type") == "tool_result" and names.get(b.get("tool_use_id")) == "Bash":
                    bash[v].append(len(text_of(b.get("content"))))

key = lambda v: tuple(int(x) if x.isdigit() else 0 for x in v.split("."))
print(f"{len(files)} transcript files read")
print("version\tsessions\tmodel calls\tBash results\tmedian characters\tlargest\tmedian growth per call (tokens)")
for v in sorted(set(bash) | set(calls), key=key):
    print(f"{v}\t{len(sessions[v])}\t{calls[v]}\t{len(bash[v])}\t{median(bash[v])}\t{max(bash[v]) if bash[v] else '-'}\t{median(growth[v])}")
