#!/usr/bin/env python3
"""[ours] Cuts the fenced code blocks out of a guide page, in order, with the indentation of the list they sit in
removed, so each one runs exactly as written. Usage: blocks.py <page.md> <out dir> <prefix> [after-marker]
Writes <prefix>1.<ext>, <prefix>2.<ext>, ... for ```bash, ```shell and ```yaml blocks (ext sh or yaml) and prints one
line per block: name, language, first line. With after-marker, only blocks after the first line containing it count,
up to the next "{{% /tab %}}" (for one tab of a tabbed page)."""
import os, sys, textwrap

page, out, prefix = sys.argv[1], sys.argv[2], sys.argv[3]
marker = sys.argv[4] if len(sys.argv) > 4 else None
lines = open(page, encoding="utf-8").read().split("\n")
if marker:
    start = next(i for i, l in enumerate(lines) if marker in l)
    end = next((i for i in range(start + 1, len(lines)) if "{{% /tab %}}" in lines[i]), len(lines))
    lines = lines[start + 1:end]
os.makedirs(out, exist_ok=True)
n, i = 0, 0
while i < len(lines):
    s = lines[i].strip()
    if s.startswith("```") and s != "```":
        lang = s[3:].strip()
        body = []
        i += 1
        while i < len(lines) and lines[i].strip() != "```":
            body.append(lines[i]); i += 1
        if lang in ("bash", "shell", "yaml"):
            n += 1
            ext = "yaml" if lang == "yaml" else "sh"
            text = textwrap.dedent("\n".join(body)).rstrip() + "\n"
            name = f"{prefix}{n}"
            open(os.path.join(out, f"{name}.{ext}"), "w", encoding="utf-8").write(text)
            print(f"{name}\t{lang}\t{text.splitlines()[0] if text.strip() else ''}")
    elif s == "```":
        i += 1
        while i < len(lines) and lines[i].strip() != "```":
            i += 1
    i += 1
