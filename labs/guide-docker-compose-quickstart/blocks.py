#!/usr/bin/env python3
"""Write every code block of the guide to its own file, so the lab uses the guide's text and not a retyped copy."""
import sys, textwrap, pathlib
src, out = sys.argv[1], pathlib.Path(sys.argv[2]); out.mkdir(parents=True, exist_ok=True)
block, lang, n = None, "", 0
for line in open(src):
    s = line.strip()
    if s.startswith("```"):
        if block is None: block, lang = [], s[3:] or "text"
        else:
            n += 1
            (out / f"{n:02d}.{lang}").write_text("\n".join(x.rstrip() for x in textwrap.dedent("".join(block)).splitlines()) + "\n")
            block = None
    elif block is not None: block.append(line)
