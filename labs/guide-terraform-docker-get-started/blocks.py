#!/usr/bin/env python3
"""Pull every code block (<pre>) out of a HashiCorp tutorial page, exactly as served, in page order.
usage: blocks.py page.html outdir   -> outdir/NN.txt, plus outdir/meta.txt (page id, name, updated_at)"""
import sys, re, json, os
from html.parser import HTMLParser
src = open(sys.argv[1], encoding="utf-8").read(); out = sys.argv[2]; os.makedirs(out, exist_ok=True)
m = re.search(r'<script id="__NEXT_DATA__"[^>]*>(.*?)</script>', src, re.S)
t = json.loads(m.group(1))["props"]["pageProps"]["tutorial"]
class P(HTMLParser):
    def __init__(s): super().__init__(); s.blocks = []; s.depth = 0
    def handle_starttag(s, tag, a):
        if tag == "pre": s.depth += 1; s.blocks.append("") if s.depth == 1 else None
        if tag == "br" and s.depth: s.blocks[-1] += "\n"
    def handle_endtag(s, tag):
        if tag == "pre": s.depth -= 1
    def handle_data(s, d):
        if s.depth: s.blocks[-1] += d
p = P(); p.feed(src)
for i, b in enumerate(p.blocks, 1):
    open(f"{out}/{i:02d}.txt", "w").write(b.rstrip("\n") + "\n")
open(f"{out}/meta.txt", "w").write(f"name: {t['name']}\nslug: {t['slug']}\nupdated_at: {t['updated_at']}\nblocks: {len(p.blocks)}\n")
print(len(p.blocks))
