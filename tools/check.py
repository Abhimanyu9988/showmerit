"""Fail the build if a page has a broken internal link, a missing share image, or counts that don't reconcile."""
import json
import pathlib
import re
import struct
import sys

SITE = pathlib.Path(__file__).resolve().parent.parent / (sys.argv[1] if len(sys.argv) > 1 else "_site")
problems = []


def exists(page, url):
    url = url.split("#")[0].split("?")[0]
    if not url:
        return True
    target = SITE / url.lstrip("/") if url.startswith("/") else (page.parent / url).resolve()
    return target.is_file() or (target / "index.html").is_file()


pages = list(SITE.rglob("*.html"))
if len(pages) < 5:
    problems.append(f"only {len(pages)} pages built")
for page in pages:
    text = page.read_text()
    name = page.relative_to(SITE)
    if "<title>" not in text:
        problems.append(f"{name}: no title")
    for url in re.findall(r'\b(?:href|src)="([^"]+)"', text):
        if not re.match(r"[a-z]+:|//", url) and not exists(page, url):
            problems.append(f"{name}: broken link {url}")
    for url in re.findall(r'abhimanyu9988\.github\.io/[^"\s<)]*', text):
        problems.append(f"{name}: old site link {url}")
    for block in re.findall(r'<script type="application/ld\+json">(.*?)</script>', text, re.S):
        json.loads(block)
    for line in re.findall(r'<p class="recheck[^"]*">(.*?)</p>', text, re.S):   # a recheck claim needs its run as proof
        if not re.fullmatch(r'<a href="https://github\.com/Abhimanyu9988/Abhimanyu9988\.github\.io/actions/runs/\d+">[^<]+</a>', line):
            problems.append(f"{name}: recheck line without its run link")
    for block in re.findall(r'<div class="finding">(.*?)</div>', text, re.S):   # a finding needs its run as proof
        if not re.search(r'<p class="proof"><a href="https://github\.com/Abhimanyu9988/Abhimanyu9988\.github\.io/actions/runs/\d+">', block):
            problems.append(f"{name}: recheck finding without its run link")
    for block in re.findall(r'<ul class="ledger verified">(.*?)</ul>', text, re.S):   # a verified line needs its run
        if block.count("<li>") != len(re.findall(r'<a class="stub[^"]*" href="https://github\.com/Abhimanyu9988/showmerit/actions/runs/\d+"', block)):
            problems.append(f"{name}: verified line without its run link")
    counted = re.search(r"<h2>Checked labs \((\d+)\)</h2>", text)
    listed = re.search(r'<ul class="ledger verified">(.*?)</ul>', text, re.S)
    if counted and int(counted.group(1)) != (listed.group(1).count("<li>") if listed else 0):
        problems.append(f"{name}: checked labs count doesn't match the list")
    shown = re.search(r"<h2>What broke \((\d+)\)</h2>", text)
    if shown and int(shown.group(1)) != text.count('<div class="finding">'):
        problems.append(f"{name}: findings count doesn't match the list")
    image = re.search(r'og:image" content="https://showmerit\.com([^"?]+)', text)
    if image:
        file = SITE / image.group(1).lstrip("/")
        if not file.is_file():
            problems.append(f"{name}: no share image {image.group(1)}")
        elif struct.unpack(">II", file.read_bytes()[16:24]) != (1200, 630):
            problems.append(f"{name}: share image isn't 1200x630")

for name in ("llms.txt", "feed.xml", "sitemap.xml"):
    if not (SITE / name).is_file():
        problems.append(f"missing {name}")
for page in (SITE / "abhimanyu/articles").glob("*/index.html"):
    if not (page.parent / "article.md").is_file():
        problems.append(f"{page.parent.name}: no article.md")

profile = SITE / "abhimanyu/index.html"
text = profile.read_text() if profile.is_file() else ""
if 'name="robots" content="noindex"' in text:     # profile page taken down: must stay a forward to the articles
    if "url=/abhimanyu/articles/" not in text:
        problems.append("profile: taken-down page doesn't forward to the articles")
elif text:
    facts = dict((k, int(v)) for k, v in re.findall(r"<dt>([^<]+)</dt><dd>(\d+)</dd>", text))
    groups = [int(n) for n in re.findall(r"<h2>(?:Code owner|Standards|Fixes and docs) \((\d+)\)</h2>", text)]
    if sum(groups) != facts.get("merged pull requests"):
        problems.append(f"profile: groups {groups} don't add up to {facts.get('merged pull requests')}")
    if facts.get("current credentials", 0) != text.count("data-cert"):
        problems.append("profile: credentials count doesn't match the list")
    if text.count('class="pr ') > facts.get("merged pull requests", 0):
        problems.append("profile: chart shows more marks than the count")

for problem in problems:
    print(problem)
print(f"{len(pages)} pages checked, {len(problems)} problems")
sys.exit(1 if problems else 0)
