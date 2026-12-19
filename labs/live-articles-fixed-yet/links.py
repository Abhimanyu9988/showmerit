"""Print every outside link in our live pages with the pages that use it. Our own pages and repos are left out."""
import collections, pathlib, re
from urllib.parse import urlsplit
root = pathlib.Path(__file__).resolve().parents[2]
found = collections.defaultdict(set)
files = list((root / "content").rglob("*.md")) + [root / "data/issues-found.json"]
for f in files:
    text = re.sub(r"```.*?```", "", f.read_text(), flags=re.S)          # commands and logs are not links
    for u in re.findall(r"https?://[^\s)>\"'`\]|]+", text):
        u = u.rstrip(".,;:*").split("#")[0]
        host = urlsplit(u).netloc.lower()
        if "." not in host or ":" in host or "$" in u or "{" in u or "<" in u: continue
        if host.endswith(("showmerit.com", "example.com", "amazonaws.com", "youtube.com", "youtu.be")): continue
        if re.match(r"https?://(raw\.)?github(usercontent)?\.com/abhimanyu9988/", u, re.I): continue
        found[u].add(f.stem)
for u in sorted(found): print(u, ",".join(sorted(found[u])), sep="\t")
