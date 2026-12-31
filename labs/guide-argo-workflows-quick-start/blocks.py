#!/usr/bin/env python3
"""[ours] Cut the ```bash blocks of a guide-as-read Markdown file into one file per block, as written.
Usage: blocks.py <file.md> <out dir> <prefix> [after-heading]
Blocks indented under a list item are dedented (MkDocs shows them that way). With after-heading, only the first
block after a line containing that text is cut (used for the Linux part of the release notes).
Prints one line per block: id, first line. Nothing in a block is changed."""
import re, sys, pathlib, textwrap

src, out, prefix = sys.argv[1], pathlib.Path(sys.argv[2]), sys.argv[3]
after = sys.argv[4] if len(sys.argv) > 4 else None
text = open(src, encoding="utf-8").read().replace("\r\n", "\n")
if after:
    i = text.find(after)
    if i < 0:
        sys.exit(f"heading {after!r} not found")
    text = text[i:]
out.mkdir(parents=True, exist_ok=True)
blocks = re.findall(r"^([ \t]*)```(?:bash|sh|shell)[ \t]*\n(.*?)^\1```", text, re.S | re.M)
if after:
    blocks = blocks[:1]
for i, (indent, block) in enumerate(blocks, 1):
    block = textwrap.dedent(block)
    bid = f"{prefix}{i}"
    (out / f"{bid}.sh").write_text(block, encoding="utf-8")
    first = next((l for l in block.splitlines() if l.strip() and not l.startswith("#")), block.splitlines()[0])
    print(f"{bid}\t{first}")
