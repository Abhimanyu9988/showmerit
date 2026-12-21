"""Writes every fenced code block of a docs page to <dir>/NN.<lang>, in page order, exactly as written (indent removed)."""
import re, sys, os, textwrap
src, out = sys.argv[1], sys.argv[2]
os.makedirs(out, exist_ok=True)
text = open(src).read()
for n, m in enumerate(re.finditer(r'^([ \t]*)```(\w*)[^\n]*\n(.*?)^\1```', text, re.S | re.M)):
    open(os.path.join(out, f"{n:02d}.{m.group(2) or 'text'}"), "w").write(textwrap.dedent(m.group(3)))
