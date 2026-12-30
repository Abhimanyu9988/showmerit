#!/usr/bin/env python3
"""[ours] Cut the ```bash blocks of a guide-as-read Markdown file into one file per block, as written.
Usage: blocks.py <file.md> <out dir> <prefix> [shortcode=value ...]
A Hugo shortcode such as {{< edge-version >}} is replaced by the value the live page showed (given on the command
line); nothing else is changed. Prints one line per block: id, first line."""
import re, sys, pathlib

src, out, prefix = sys.argv[1], pathlib.Path(sys.argv[2]), sys.argv[3]
subs = dict(a.split("=", 1) for a in sys.argv[4:])
text = open(src, encoding="utf-8").read()
for k, v in subs.items():
    text = text.replace("{{< %s >}}" % k, v)
out.mkdir(parents=True, exist_ok=True)
for i, block in enumerate(re.findall(r"^```bash\n(.*?)^```", text, re.S | re.M), 1):
    bid = f"{prefix}{i}"
    (out / f"{bid}.sh").write_text(block, encoding="utf-8")
    first = next((l for l in block.splitlines() if l.strip() and not l.startswith("#")), block.splitlines()[0])
    print(f"{bid}\t{first}")
