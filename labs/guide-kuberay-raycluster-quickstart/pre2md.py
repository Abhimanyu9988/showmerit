# [ours] turns each highlighted code block of a rendered docs.ray.io page into a ```<lang> fenced block, in page order
import re, html, sys
src = open(sys.argv[1], encoding="utf-8").read()
main = src[src.find('<article'):src.find('</article>')] if '<article' in src else src
out = ["<!-- code blocks of %s, in page order, cut from the live page's HTML (read 2 Jan 2027) -->" % sys.argv[2]]
for m in re.finditer(r'<div class="highlight-(\w+) notranslate"><div class="highlight"><pre>(.*?)</pre>', main, re.S):
    lang, body = m.group(1), html.unescape(re.sub(r'<[^>]+>', '', m.group(2))).rstrip("\n")
    out += ["", "```" + lang, body, "```"]
print("\n".join(out))
