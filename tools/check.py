"""Fail the build if a page has a broken internal link, a missing share image, or counts that don't reconcile."""
import base64
import hashlib
import json
import pathlib
import re
import struct
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
SITE = ROOT / (sys.argv[1] if len(sys.argv) > 1 else "_site")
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

for url in re.findall(r"url\(([^)]+)\)", (SITE / "style.css").read_text()):
    if not (SITE / url).is_file():
        problems.append(f"style.css: missing {url}")

for name in ("llms.txt", "feed.xml", "sitemap.xml"):
    if not (SITE / name).is_file():
        problems.append(f"missing {name}")
for page in (SITE / "abhimanyu/articles").glob("*/index.html"):
    if not (page.parent / "article.md").is_file():
        problems.append(f"{page.parent.name}: no article.md")

stub = SITE / "abhimanyu/index.html"                # profile page taken down: only a forward to the articles may live here
text = stub.read_text() if stub.is_file() else ""
if 'name="robots" content="noindex"' not in text or "url=/abhimanyu/articles/" not in text:
    problems.append("profile: the taken-down page must only forward to the articles")

home = (SITE / "index.html").read_text()
for line in re.findall(r'<li class="(?:works|broke)">.*?</li>', home, re.S):   # every marked claim needs its run
    if not re.search(r'<a class="run-link" href="https://github\.com/Abhimanyu9988/(?:Abhimanyu9988\.github\.io|showmerit)/actions/runs/\d+"', line):
        problems.append("main page: a tested claim without its run link")
tally = re.search(r'<p class="tally">(\d+) labs have a Sunday check\. [^:]+: ([^.]+)\.', home)
checks = (SITE / "abhimanyu/verified/index.html").read_text()
if tally:                                           # the counts must match the lines they link to
    listed = re.findall(r'<a class="stub[^"]*" href="[^"]+" aria-label="Check run[^"]*"><span>([^<]+)</span>', checks)
    said = {word: int(n) for n, word in re.findall(r"(\d+) (held up|broke|gave no result)", tally[2])}
    real = {name: listed.count(word) for name, word in (("held up", "Works"), ("broke", "Broke"), ("gave no result", "Not run")) if word in listed}
    if int(tally[1]) != len(listed) or said != real:
        problems.append(f"main page: says {tally[1]} {said}, the checks page lists {len(listed)} {real}")

# The labs page: every count matches its list, and every lab links its run (or its article) and its files.
labs = (SITE / "labs/index.html").read_text()
total = 0
for said, block in re.findall(r'<h2>[^<]* \((\d+)\)</h2><ul class="ledger labs">(.*?)</ul>', labs, re.S):
    rows = block.split('<li id="')[1:]
    total += len(rows)
    if int(said) != len(rows):
        problems.append(f"labs page: a heading says {said}, its list has {len(rows)}")
    for row in rows:
        proof = r'class="stub[^"]*" href="(?:https://github\.com/Abhimanyu9988/(?:showmerit|Abhimanyu9988\.github\.io)/actions/runs/\d+|/abhimanyu/articles/[\w-]+/)"'
        if not re.search(proof, row) or "https://github.com/Abhimanyu9988/showmerit/tree/main/labs/" not in row:
            problems.append(f"labs page: {row.split(chr(34))[0]} has no run or no files")
if not total or f"<p>{total} things we ran for real." not in labs or f'<a href="/labs/">See all {total} labs</a>' not in home:
    problems.append(f"labs page: the total isn't the {total} labs listed")

# The news page: each day's count matches its stories, every story links a maker's page, and a tested one links its run.
news = (SITE / "news/index.html").read_text()
for day, said, block in re.findall(r'id="(\d{4}-\d{2}-\d{2})"><h2>[^<]* \((\d+)\)</h2>(.*?)</section>', news, re.S):
    stories = re.findall(r'<article class="news-story[^"]*">(.*?)</article>', block, re.S)
    if int(said) != len(stories):
        problems.append(f"news {day}: the heading says {said}, there are {len(stories)}")
    for x in stories:
        if not re.search(r'Official source: <a href="https://', x) or ("Tested by us." in x) != ("/actions/runs/" in x) or ("Tested by us." in x) == ("Not tested by us." in x):
            problems.append(f"news {day}: {re.sub('<[^>]+>', '', re.search('<h3>(.*?)</h3>', x)[1])}: needs its source, and either our run or 'Not tested by us.'")

for path in SITE.rglob("*.html"):                   # an old saved style.css on a new page looks broken (15 Dec 2026)
    for url in re.findall(r'(?:href|src)="(/[a-z-]+\.(?:css|js))"', path.read_text()):
        problems.append(f"{path.relative_to(SITE)}: {url} has no version, so browsers may use an old copy")

# The issues we found: the count on both pages must match the list, and every entry needs our proof and the project's thread.
page = (SITE / "issues-found/index.html").read_text()
entries = re.findall(r'<div class="finding issue" id="[^"]+">(.*?)</div>', page, re.S)
fixed = sum('<span class="status">Fixed by the project</span>' in x for x in entries)
line = f"{len(entries)} issue{'s' if len(entries) != 1 else ''} found: {fixed} fixed by the project, {len(entries) - fixed} still open"
if not entries or page.count(line) < 2 or f"<h2>The list ({len(entries)})</h2>" not in page or f'<a href="/issues-found/">{line}</a>' not in home:
    problems.append("issues found: the counts don't match the list")
for x in entries:
    proof = re.search(r'<p class="proof">(.*?)</p>', x, re.S)
    links = re.findall(r'href="([^"]+)"', proof[1]) if proof else []
    ours = [u for u in links if u.startswith("https://github.com/Abhimanyu9988/")]
    theirs = [u for u in links if re.fullmatch(r"https://github\.com/(?!Abhimanyu9988/)[\w.-]+/[\w.-]+/(?:issues|pull)/\d+", u)]
    if not ours or not theirs:
        problems.append(f"issues found: {re.search('<h3>(.*?)</h3>', x)[1]}: needs our proof and the project's own link")

# Every open bug we wrote an article about has a "tell me when it's fixed" box in that article (Abhi, 18 Dec 2026).
for f in json.loads((ROOT / "data/issues-found.json").read_text())["found"]:
    if f.get("article") and not f.get("fixed") and (SITE / "join/index.html").exists():
        shown = (SITE / "abhimanyu/articles" / f["article"] / "index.html").read_text()
        if 'class="fix-box"' not in shown:
            problems.append(f"issues found: {f['id']} is open, so its article needs fix_alert in its front matter (tools/fix_alerts.py says how)")

# The feature gate page: its rows and every count on it must match the lab's own lists, and nothing from outside may run there.
tool = (SITE / "tools/kubernetes-1-38-feature-gates/index.html").read_text()
lab = ROOT / "labs/kubernetes-1-38-upgrade-checks-rc-1-vs-1-37/evidence/v1.38.0"
removed = [(lab / run / f"gates-removed-{part}.txt").read_text().split() for run in ("run1", "run2") for part in ("apiserver", "kubelet")]
listed = re.findall(r'<tr id="(\w+)"><td><code>(\w+)</code>', tool)
if not listed or any([name for name, _ in listed] != names or [name for _, name in listed] != names for names in removed):
    problems.append("feature gate page: the rows don't match the lab's lists")
for said in re.findall(r"All (\d+) (?:Names|feature gates)|knows (\d+) feature|The (\d+) removed|same (\d+) names|of the (\d+) were", tool):
    if int("".join(said)) != len(listed):
        problems.append(f"feature gate page: says {''.join(said)}, lists {len(listed)}")
ga = sum(line.split("\t")[1] == "" for line in (lab / "run1/old-apiserver-gates.tsv").read_text().splitlines() if line.split("\t")[0] in removed[0])
if f"{ga} of the {len(listed)} were GA" not in tool or f"not the other {len(listed) - 1}." not in tool or tool.count("<td>GA</td>") != ga:
    problems.append("feature gate page: the GA count or the count of untried gates doesn't match the lab")
stage = {"": "GA", "DEPRECATED": "Deprecated", "ALPHA": "Alpha"}
for row in (line.split("\t") for line in (lab / "run1/old-apiserver-gates.tsv").read_text().splitlines()):
    if row[0] in removed[0] and f'<code>{row[0]}</code></td><td>{stage[row[1]]}</td><td>{"on" if row[2] == "1" else "off"}</td>' not in tool:
        problems.append(f"feature gate page: the row of {row[0]} doesn't match the lab")
# The whole rule, right after the charset, and exactly the scripts we expect: the data block, the https redirect and gates.js.
scripts = re.findall(r"<script\b([^>]*)>(.*?)</script>", tool, re.S | re.I)
redirect = [body for attrs, body in scripts if not attrs]
allowed = base64.b64encode(hashlib.sha256(redirect[0].encode()).digest()).decode() if redirect else ""
policy = (f"default-src 'none'; script-src 'self' 'sha256-{allowed}'; style-src 'self'; font-src 'self'; "
          "img-src 'self' https://abhimanyu9988.goatcounter.com/count; connect-src 'none'; form-action 'none'; base-uri 'none'")
if f'<head>\n<meta charset="utf-8"><meta http-equiv="Content-Security-Policy" content="{policy}">' not in tool:
    problems.append("feature gate page: its content security policy changed or moved")
kinds = [re.sub(r"[0-9a-f]{8}", "*", attrs.strip()) for attrs, _ in scripts]
if kinds != ['type="application/ld+json"', "", 'src="/gates.js?v=*" defer'] or tool.lower().count("<script") != 3:
    problems.append(f"feature gate page: people paste configs there, so only our own scripts may load, found {kinds}")

# Google uses lastmod only if it's accurate, so the sitemap, the page's dateModified and its visible dates must agree
for url, lastmod in re.findall(r"<loc>https://showmerit\.com([^<]*)</loc>(?:<lastmod>([^<]*)</lastmod>)?", (SITE / "sitemap.xml").read_text()):
    page = SITE / url.lstrip("/") / "index.html"
    modified = re.search(r'"dateModified": "(\d{4}-\d{2}-\d{2})', page.read_text()) if page.is_file() else None
    if modified and lastmod != modified[1]:
        problems.append(f"sitemap: {url} has lastmod {lastmod or 'none'}, the page says dateModified {modified[1]}")
for page in (SITE / "explained").glob("*/index.html"):
    text = page.read_text()
    shown = re.search(r"<span>Published (\d+ \w+ \d{4})(?: · Updated (\d+ \w+ \d{4}))?</span>", text)
    dates = re.search(r'"datePublished": "([^"]+)", "dateModified": "([^"]+)"', text)
    if not shown or not dates:
        problems.append(f"{page.parent.name}: no Published line or dates in its schema")
        continue
    day = lambda iso: f"{int(iso[8:])} {['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'][int(iso[5:7]) - 1]} {iso[:4]}"
    if shown[1] != day(dates[1]) or (shown[2] or shown[1]) != day(dates[2]):
        problems.append(f"{page.parent.name}: the dates on the page don't match its schema")

for problem in problems:
    print(problem)
print(f"{len(pages)} pages checked, {len(problems)} problems")
sys.exit(1 if problems else 0)
