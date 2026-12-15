"""Build the ShowMerit site from data/ and content/ into _site/. Links are root-absolute unless --preview is set."""
import datetime
import html
import json
import pathlib
import re
import shutil
import sys

import frontmatter
import markdown

ROOT = pathlib.Path(__file__).resolve().parent
OUT = ROOT / ("_preview" if "--preview" in sys.argv else "_site")
PREVIEW = "--preview" in sys.argv
SITE = "https://showmerit.com"
GOATCOUNTER = "https://abhimanyu9988.goatcounter.com/count"
JOIN_API = re.compile(r"https://[a-z0-9]{6,20}\.execute-api\.[a-z0-9-]+\.amazonaws\.com")


def join_endpoint():
    """The Join the team API, saved by the join workflow after it deploys. Until then the page and its links stay hidden."""
    try:
        found = json.loads((ROOT / "data/join.json").read_text()).get("endpoint", "")
    except (OSError, ValueError, AttributeError):
        return ""
    return found if isinstance(found, str) and JOIN_API.fullmatch(found) else ""


JOIN = join_endpoint()
INDEXNOW_KEY = "12e28cedda84667ed629a944c5c211ea"            # public by design: Bing and other IndexNow engines read /<key>.txt to confirm the site is ours
MONTHS = "Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec".split()
GROUPS = [("owner", "Code owner"), ("std", "Standards"), ("fix", "Fixes and docs")]
e = html.escape


def short(date):
    return f"{MONTHS[int(date[5:7]) - 1]} {int(date[8:])}"


def full(date):
    return f"{int(date[8:])} {MONTHS[int(date[5:7]) - 1]} {date[:4]}"


def plain_title(title):
    """Split a pull request title into its readable words and its component, keeping GitHub's wording."""
    scopes = []
    rest = title.strip()
    while True:
        tag = re.match(r"\[([^\]]+)\]\s*", rest)
        if not tag:
            break
        scopes.append(tag.group(1))
        rest = rest[tag.end():]
    prefix = re.match(r"(?:docs|fix|feat|chore)\(([^)]+)\):\s*|([a-z0-9-]+/[a-z0-9_-]+):\s*", rest)
    if prefix:
        scopes.append(prefix.group(1) or prefix.group(2))
        rest = rest[prefix.end():]
    scopes = [s for s in scopes if s != "chore"]
    return rest[:1].upper() + rest[1:], " / ".join(scopes)


def load_contributions(profile):
    rows = json.loads((ROOT / "data/contributions.json").read_text())
    shown = [r for r in rows if f"{r['repo']}#{r['number']}" not in profile["hide"]]
    for r in shown:
        r["project"] = profile["projects"].get(r["repo"], r["repo"].split("/")[1])
        r["plain"], r["scope"] = plain_title(r["title"])
        r["short_repo"] = r["repo"].split("/")[1].replace("opentelemetry-", "")
        if "code owner" in r["title"].lower():
            r["kind"] = "owner"
        elif r["repo"].endswith("/semantic-conventions"):
            r["kind"] = "std"
        else:
            r["kind"] = "fix"
    return shown


def loosen_lists(text):
    """Python-Markdown needs a blank line before a list, including inside a quote."""
    lines, fenced = [], False
    item = re.compile(r"^(> ?)?(\s*)([-*]|\d+\.) ")
    for line in text.split("\n"):
        if line.lstrip("> ").startswith("```"):
            fenced = not fenced
        previous = lines[-1] if lines else ""
        if not fenced and item.match(line) and previous.strip(" >") and not item.match(previous) and not previous.startswith("  "):
            lines.append(">" if line.startswith(">") else "")
        lines.append(line)
    return "\n".join(lines)


def load_articles(profile):
    articles = []
    for path in (ROOT / "content" / profile["slug"] / "articles").glob("*.md"):
        post = frontmatter.load(path)
        words = len(post.content.split())
        body = markdown.markdown(loosen_lists(post.content), extensions=["fenced_code", "tables", "sane_lists", "toc"])
        body = body.replace("<table>", '<div class="tablewrap"><table>').replace("</table>", "</table></div>")
        articles.append({**post.metadata, "slug": path.stem, "body": body, "minutes": max(1, round(words / 220)),
                         "date": str(post["date"]),
                         "url": f"/{profile['slug']}/articles/{path.stem}/",
                         "share": f"/{profile['slug']}/articles/{path.stem}/share.png"})
    return sorted(articles, key=lambda a: a["date"], reverse=True)


VIDEO_ID = re.compile(r"[A-Za-z0-9_-]{11}")


def load_explained():
    """Plain-language "What is X?" pages, one per Explained Simply video (content/explained/<slug>.md)."""
    pages = []
    for path in sorted((ROOT / "content" / "explained").glob("*.md")):
        post = frontmatter.load(path)
        if not VIDEO_ID.fullmatch(str(post.get("video", ""))):
            raise SystemExit(f"{path.name}: video must be a YouTube video id")
        if any(not str(src.get("url", "")).startswith("https://") for src in post.get("sources", [])):
            raise SystemExit(f"{path.name}: every source needs an https:// link")
        body = markdown.markdown(post.content, extensions=["sane_lists", "toc"])
        pages.append({**post.metadata, "slug": path.stem, "body": body, "source": post.content, "date": str(post["date"]),
                      "video_date": str(post["video_date"]), "url": f"/explained/{path.stem}/"})
    return sorted(pages, key=lambda x: x["question"].lower())


def video_html(vid, title):
    """A click-to-play YouTube player: only a thumbnail image (sent without a referrer) until the reader clicks, then a youtube-nocookie player."""
    return (f'<figure class="video"><a class="play" href="https://www.youtube.com/shorts/{vid}" data-video="{vid}" '
            f'aria-label="Play the video: {e(title)}"><img src="https://i.ytimg.com/vi/{vid}/hqdefault.jpg" alt="" '
            f'width="480" height="360" loading="lazy" referrerpolicy="no-referrer"><span>Play the video</span></a>'
            f'<figcaption>{e(title)} (ShowMerit Labs on YouTube)</figcaption></figure>')


def video_schema(vid, title, description, uploaded):
    return {"@type": "VideoObject", "name": title, "description": description,
            "thumbnailUrl": f"https://i.ytimg.com/vi/{vid}/hqdefault.jpg", "uploadDate": uploaded,
            "embedUrl": f"https://www.youtube-nocookie.com/embed/{vid}", "url": f"https://www.youtube.com/shorts/{vid}",
            "publisher": {"@id": f"{SITE}/#org"}}

def load_rechecks():
    """Lab recheck results, refreshed by tools/rechecks.py. A missing or broken file shows no lines."""
    try:
        return json.loads((ROOT / "data/rechecks.json").read_text()).get("articles") or {}
    except (OSError, ValueError, AttributeError):
        return {}


def load_verified():
    """The copied labs' check results, refreshed by tools/verified.py. A missing or broken file shows the empty page."""
    try:
        return json.loads((ROOT / "data/verified.json").read_text()).get("labs") or {}
    except (OSError, ValueError, AttributeError):
        return {}


def verified_line(rec):
    """(status word, text, failed) for one lab, or None when it has no check yet. Every word comes from the run."""
    if not rec.get("has_check"):
        return None
    p, n = rec["pinned"], rec["newest"]
    if p["passed"] is None:
        return "Not run", "The check didn't finish on this run, so there is no result.", False
    pinned = ("Works" if p["passed"] else "Broke") + " with its pinned versions" + (f" ({version_text(p['versions'])})" if p["versions"] else "")
    if not p["passed"] and p["step"]:
        pinned += f", at step: {p['step']}"
    if n.get("same_as_pinned"):
        newest, newest_failed = "Nothing it pins has a newer release.", False
    elif n["passed"] is None:
        newest, newest_failed = "The newest-versions run didn't finish, so there is no result for it.", False
    else:
        newest_failed = not n["passed"]
        newest = ("Works" if n["passed"] else "Broke") + f" with the newest ({version_text(n['versions'])})"
        if newest_failed and n["step"]:
            newest += f", at step: {n['step']}"
    failed = not p["passed"] or newest_failed
    return ("Broke" if failed else "Works"), f"{pinned}. {newest}", failed


def verified_page(profile, labs):
    """Test page: our labs copied into verified-labs/ and checked the way any user's repo would be."""
    rows, waiting = [], []
    for lab, rec in labs.items():
        line = verified_line(rec)
        if not line:
            waiting.append(f'<li><div class="claim">{e(rec["title"])}<small>No check.sh yet, so nothing to run.</small></div></li>')
            continue
        word, text, failed = line
        day = full(rec["date"])
        how = "weekly run" if rec["trigger"] == "weekly" else (f"commit {rec['commit'][:7]}" if rec["commit"] else "commit")
        rows.append(f'<li><div class="claim">{e(rec["title"])}<small>{e(text)}</small></div>'
                    f'<a class="stub{" broke" if failed else ""}" href="{e(rec["run"])}" aria-label="Check run for {e(rec["title"])}, {day}, on GitHub">'
                    f'<span>{word}</span><span>{day}, {e(how)}</span><span>View on GitHub</span></a></li>')
    checked = f'<ul class="ledger verified">{"".join(rows)}</ul>' if rows else "<p>No check has run yet.</p>"
    rest = f'<section class="wrap found-list"><h2>No check yet ({len(waiting)})</h2><ul class="ledger">{"".join(waiting)}</ul></section>' if waiting else ""
    content = f"""<main><section class="person wrap"><h1>Verified labs</h1>
<p>Each lab here lives in a GitHub repo and is checked by GitHub Actions on every commit that changes it, and every
week against the newest releases of what it uses. The result on each line links to the run that produced it.</p></section>
<section class="wrap found-list"><h2>Checked labs ({len(rows)})</h2>{checked}</section>{rest}</main>"""
    return page(f"Verified labs by {profile['name']}", "Labs checked on every commit and every week against the newest versions, with the run as proof.",
                f"/{profile['slug']}/verified/", content, image=f"/{profile['slug']}/share.png")


FINDING_RUN = re.compile(r"https://github\.com/Abhimanyu9988/Abhimanyu9988\.github\.io/actions/runs/\d+")
FINDING_LINK = re.compile(r"https://github\.com/[\w.-]+/[\w.-]+/(?:issues|pull)/\d+")


def load_findings():
    """What a recheck found when something broke (data/recheck-findings.json, written by hand). A finding without its
    run link, or with an upstream link that isn't a GitHub issue or pull request, is left out, so no claim shows unproven."""
    try:
        found = json.loads((ROOT / "data/recheck-findings.json").read_text()).get("findings") or []
    except (OSError, ValueError, AttributeError):
        return []
    try:   # tools/refresh.py saves whether each linked upstream item is done; missing or broken means "use the file"
        upstream = json.loads((ROOT / "data/upstream.json").read_text())
        upstream = upstream if isinstance(upstream, dict) else {}
    except (OSError, ValueError):
        upstream = {}
    fixes, rechecks = clean_fixes(), load_rechecks()  # the pipeline's fix watch, and the recheck results
    out = []
    for f in found:
        if not isinstance(f, dict) or not all(isinstance(f.get(k), str) and f[k] for k in ("article", "date", "run", "what")):
            continue
        if not re.fullmatch(r"[a-z0-9-]{1,120}", f["article"]) or not re.fullmatch(r"\d{4}-\d{2}-\d{2}", f["date"]) \
                or not FINDING_RUN.fullmatch(f["run"]):
            continue
        issues = [i for i in f.get("issues") or [] if isinstance(i, dict) and isinstance(i.get("url"), str)
                  and FINDING_LINK.fullmatch(i["url"]) and isinstance(i.get("label"), str)]
        if len(issues) != len(f.get("issues") or []):
            continue
        status = f.get("status") if f.get("status") in ("open", "fixed") else "open"
        fix = fixes.get(f["article"]) if isinstance(fixes.get(f["article"]), dict) else {}
        if status != "fixed":
            if passed_after(rechecks.get(f["article"]), f["date"]):
                status = "fixed"                    # a recheck passed after the finding: the lab works again
            elif fix.get("released_in"):
                status = "released"
            elif fix.get("merged") is True or any(upstream.get(i["url"], {}).get("done") is True for i in issues):
                status = "merged"                   # merged or closed as completed upstream, in no release yet
        out.append({**f, "issues": issues, "status": status, "fix": fix})
    return sorted(out, key=lambda f: f["date"], reverse=True)


STATUS = {"open": "Open", "merged": "Fixed upstream, not in a release yet", "released": "Fix released, recheck pending",
          "fixed": "Recheck passed"}
VERSION = re.compile(r"\d+\.\d+\.\d+")


def clean_fixes():
    """data/fixes.json, copied by tools/rechecks.py from the pipeline's fix watch. Only version-shaped values and dates are
    kept, so nothing else from that file can reach a page. Missing or broken means no fix line."""
    try:
        data = json.loads((ROOT / "data/fixes.json").read_text())
    except (OSError, ValueError):
        return {}
    out = {}
    for slug, r in (data if isinstance(data, dict) else {}).items():
        if not isinstance(r, dict):
            continue
        keep = {"merged": r.get("merged") is True}
        for k in ("released_in", "agent"):
            if isinstance(r.get(k), str) and VERSION.fullmatch(r[k]):
                keep[k] = r[k]
        for k in ("merged_on", "recheck_started"):
            if isinstance(r.get(k), str) and re.fullmatch(r"\d{4}-\d{2}-\d{2}", r[k]):
                keep[k] = r[k]
        out[slug] = keep
    return out


def passed_after(record, day):
    """Whether the paid recheck, or the free one with the newest versions, passed after `day`."""
    record = record or {}
    aws, free = record.get("aws") or {}, record.get("free") or {}
    if aws.get("passed") is True and aws.get("date", "") > day:
        return True
    return free.get("date", "") > day and any(r.get("set") == "newest" and r.get("passed") for r in free.get("results") or [])


def fix_text(f):
    """Where the upstream fix is: released, waiting for the lab's newest versions, or the recheck started."""
    fix = f.get("fix") or {}
    if f["status"] == "fixed":
        return "A recheck after the fix passed. The lab works again with the newest versions."
    if f["status"] == "released":
        text = f"Released in {fix['released_in']}."
        if fix.get("recheck_started"):
            return text + f" The lab's recheck started on {full(fix['recheck_started'])}, and its result shows here."
        if fix.get("agent"):
            return text + (f" The newest OpenTelemetry Operator still injects {fix['agent']}, so the lab is rechecked "
                           "automatically once it ships the fix.")
        return text + " The lab is rechecked automatically."
    if f["status"] == "merged":
        return ("Merged upstream" + (f" on {full(fix['merged_on'])}" if fix.get("merged_on") else "") +
                ", and no release has it yet. The lab is rechecked automatically once a release reaches it.")
    return ""


def finding_html(f, article=None):
    """One finding: the date, what broke, why, the workaround, and the proof links."""
    where = f' in <a href="{article["url"]}">{e(article["title"])}</a>' if article else ""
    parts = [f'<p class="when">{full(f["date"])}{where}. <span class="status">{STATUS.get(f["status"], "Open")}</span></p>',
             f'<p>{e(f["what"])}</p>']
    if f.get("versions"):
        parts.append(f'<p><b>Tested with</b> {e(f["versions"])}</p>')
    if f.get("cause"):
        parts.append(f'<p><b>Why</b> {e(f["cause"])}</p>')
    if f.get("workaround"):
        parts.append(f'<p><b>Workaround</b> {e(f["workaround"])}</p>')
    if fix_text(f):
        parts.append(f'<p><b>Fix</b> {e(fix_text(f))}</p>')
    links = [f'<a href="{e(f["run"])}">The recheck run</a>'] + [f'<a href="{e(i["url"])}">{e(i["label"])}</a>' for i in f["issues"]]
    parts.append(f'<p class="proof">{" · ".join(links)}</p>')
    return f'<div class="finding">{"".join(parts)}</div>'


def headline(versions):
    """The versions a reader cares about: the agent and charts, or the images when the lab pins nothing else."""
    main = {k: v for k, v in versions.items() if k == "agent" or k.endswith(" chart")}
    return main or dict(list(versions.items())[:2])


def version_text(*sets):
    """'agent 2.33.1 and 2.34.0, keda chart 2.21.0' for one or two version sets."""
    keys = list(dict.fromkeys(k for vs in sets for k in headline(vs)))
    parts = []
    for k in keys:
        seen = list(dict.fromkeys(vs[k] for vs in sets if k in vs))
        parts.append(f"{k} {' and '.join(seen)}")
    return ", ".join(parts) or "the lab as published"


def recheck_line(record):
    """One line with the latest recheck, linked to its run: (text, run, failed), or None when there is none yet."""
    free = record.get("free") if (record.get("free") or {}).get("results") else None
    aws = record.get("aws")
    if not free and not aws:
        return None
    if aws and (not free or aws["date"] >= free["date"]):
        day = full(aws["date"])
        if aws["passed"]:
            return f"Rechecked {day}: works with {version_text(aws['versions'])} (on AWS)", aws["run"], False
        return f"Recheck on {day} failed with {version_text(aws['versions'])}, investigating (on AWS)", aws["run"], True
    day = full(free["date"])
    sets = {r["set"]: r for r in free["results"]}
    article, newest = sets.get("article"), sets.get("newest")
    where = " (on a GitHub runner)"
    if all(r["passed"] for r in free["results"]):
        if newest:
            return f"Rechecked {day}: works with {version_text(article['versions'], newest['versions'])}{where}", free["run"], False
        tail = ", still the newest" if free.get("newest_is_article") else ""
        return f"Rechecked {day}: works with {version_text(article['versions'])}{tail}{where}", free["run"], False
    if article and article["passed"]:
        return (f"Recheck on {day}: works with {version_text(article['versions'])}; failed with "
                f"{version_text(newest['versions'])}, investigating{where}"), free["run"], True
    failed = [r["versions"] for r in free["results"] if not r["passed"]]
    return f"Recheck on {day} failed with {version_text(*failed)}, investigating{where}", free["run"], True


def recheck_date(record):
    """The date of the run recheck_line shows (the newer of the GitHub-runner and AWS rechecks), or None."""
    free = record.get("free") if (record.get("free") or {}).get("results") else None
    aws = record.get("aws")
    if aws and (not free or aws["date"] >= free["date"]):
        return aws["date"]
    return free["date"] if free else None


def recheck_html(record):
    line = recheck_line(record or {})
    if not line:
        return ""
    text, run, failed = line
    return f'<p class="recheck{" failed" if failed else ""}"><a href="{e(run)}">{e(text)}</a></p>'


def load_badges():
    return json.loads((ROOT / "data/credly.json").read_text())


def clean(text):
    return re.sub(r"[\u2013\u2014]", "-", text).lower()


def holds(badge, code, title):
    """A badge counts if it is the named exam, and is still valid when the title needs active certifications."""
    name = clean(badge["name"])
    if title.get("active_only") and badge.get("expires") and badge["expires"] < datetime.date.today().isoformat():
        return False
    wanted = title.get("requires_names", {}).get(code)
    return wanted in name if wanted else name.startswith(code.lower() + ":") or name == code.lower()


def goal(title, badges):
    codes = title.get("requires") or list(title["requires_names"])
    steps = [{"code": c, "badge": next((b for b in badges if holds(b, c, title)), None)} for c in codes]
    done = sum(bool(s["badge"]) for s in steps)
    earned = any(clean(b["name"]) == title.get("earned_badge") for b in badges)
    return {**title, "steps": steps, "done": done, "total": len(steps), "earned": earned}


def load_goals(profile, badges):
    """Show a title when someone has started it or pinned it, until they earn it."""
    titles = json.loads((ROOT / "data/titles.json").read_text())
    goals = [goal(t, badges) for t in titles]
    shown = [g for g in goals if not g["earned"] and g["done"] < g["total"] and (g["done"] or g["id"] in profile["goals"])]
    return sorted(shown, key=lambda g: g["done"] / g["total"], reverse=True), [g for g in goals if g["earned"]]


def page(title, description, path, content, image="/share.png", kind="website", schema=None, author=None, published=None):
    canonical = SITE + path
    extra = (f'\n<meta name="author" content="{e(author)}">' if author else "") + \
            (f'<meta property="article:published_time" content="{e(published)}"><meta property="article:author" content="{e(author)}">' if published else "")
    file = ROOT / "static" / image.lstrip("/")
    if file.is_file():                    # LinkedIn keeps an image by its address, so a new picture needs a new address
        image += "?v=" + __import__("hashlib").sha1(file.read_bytes()).hexdigest()[:8]
    data = ""
    if schema:
        text = json.dumps(schema, ensure_ascii=False).replace("<", "\\u003c")
        data = f'<script type="application/ld+json">{text}</script>\n'
    return f"""<!doctype html>
<html lang="en"><head>
<meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover">
<meta name="google-site-verification" content="fKPAsVH1s4Ios4jSC3C3rjl4uSPWU-tZEZHsxFx9g4M">
<title>{e(title)}</title>
<meta name="description" content="{e(description)}">
<link rel="canonical" href="{canonical}">
<link rel="alternate" type="application/rss+xml" title="ShowMerit articles" href="/feed.xml">
{data}<meta property="og:type" content="{kind}"><meta property="og:site_name" content="ShowMerit">
<meta property="og:title" content="{e(title)}"><meta property="og:description" content="{e(description)}">
<meta property="og:url" content="{canonical}"><meta property="og:image" content="{SITE}{image}">
<meta property="og:image:width" content="1200"><meta property="og:image:height" content="630">{extra}
<meta name="twitter:card" content="summary_large_image"><meta name="twitter:image" content="{SITE}{image}"><meta property="og:locale" content="en_US">
<script>if (location.protocol === "http:" && location.hostname.endsWith("showmerit.com")) location.replace("https://showmerit.com" + location.pathname + location.search + location.hash);</script>
<link rel="icon" href="/favicon.svg" type="image/svg+xml">
<link rel="stylesheet" href="/style.css">
<script data-goatcounter="{GOATCOUNTER}" async src="https://gc.zgo.at/count.js"></script>
</head><body>
<header class="bar"><div class="wrap"><a class="brand" href="/">ShowMerit</a>
<nav><a href="/explained/">Explained</a><a href="/abhimanyu/articles/">Articles</a><a href="/abhimanyu/rechecks/">Rechecks</a><a href="/claude/">Claude</a>{'<a href="/join/">Join</a>' if JOIN else ''}</nav></div></header>
{content}
<footer><div class="wrap"><span>ShowMerit. Every line links to its proof.</span><span>Free for now.</span></div></footer>
</body></html>
"""


def row(r):
    owner = " owner" if r["kind"] == "owner" else ""
    detail = f'{r["project"]} / {r["scope"]}' if r["scope"] else r["project"]
    return (f'<li><div class="claim">{e(r["plain"])}<small>{e(detail)}</small></div>'
            f'<a class="stub{owner}" href="{e(r["url"])}" aria-label="Proof: {e(r["short_repo"])} pull request {r["number"]}">'
            f'<span>{e(r["short_repo"])} #{r["number"]}</span><span>{short(r["date"])}</span></a></li>')


def article_row(a):
    return (f'<li><div class="claim"><a href="{a["url"]}">{e(a["title"])}</a></div>'
            f'<a class="stub" href="{a["url"]}" aria-label="Read: {e(a["title"])}">'
            f'<span>{short(a["date"])}</span><span>{a["minutes"]} min read</span></a></li>')


def chart(rows, today):
    recent = [r for r in rows if (today - datetime.date.fromisoformat(r["date"])).days <= 90]
    days = [datetime.date.fromisoformat(r["date"]) for r in recent]
    start, end = min(days) - datetime.timedelta(days=3), max(days) + datetime.timedelta(days=3)
    span = (end - start).days
    x = lambda d: round((d - start).days / span * 100, 2)
    ticks = [start + datetime.timedelta(days=round(span * i / 4)) for i in range(5)]
    axis = "".join(f'<span style="left:{x(t)}%">{short(t.isoformat())}</span>' for t in ticks)
    lanes = ""
    projects = sorted({r["project"] for r in recent}, key=lambda p: -sum(r["project"] == p for r in recent))
    for project in projects:
        marks, seen = "", {}
        for r in [r for r in recent if r["project"] == project]:
            n = seen[r["date"]] = seen.get(r["date"], 0) + 1
            left = x(datetime.date.fromisoformat(r["date"]))
            top = 50 + [0, -32, 32][n - 1]
            side = "r" if left > 55 else "l"
            owner = " owner" if r["kind"] == "owner" else ""
            label = f'{short(r["date"])}: {e(r["plain"])}'
            marks += (f'<a class="pr {side}{owner}" href="{e(r["url"])}" style="left:{left}%;top:{top}%" '
                      f'aria-label="{label}"><i></i><span>{label}</span></a>')
        total = sum(r["project"] == project for r in recent)
        lanes += (f'<div class="lane"><b>{e(project)}</b><div class="track">{marks}</div>'
                  f'<div class="count">{total} merged</div></div>')
    return f"""<section class="apm" aria-labelledby="apm-title"><div class="wrap">
<h2 id="apm-title">Merged work across projects</h2>
<p class="lead">Refreshed daily from GitHub. Each mark opens the pull request.</p>
<div class="axis"><span></span><div class="ticks">{axis}</div><span></span></div>
{lanes}
<div class="legend"><span><i></i>Merged pull request</span><span><i class="owner"></i>Became code owner</span></div>
</div></section>"""


def goals_section(goals):
    if not goals:
        return ""
    cards = ""
    for g in goals:
        stamps = ""
        for s in g["steps"]:
            if s["badge"]:
                stamps += f'<a class="stamp done" href="{e(s["badge"]["url"])}" aria-label="{e(s["code"])}: passed, open proof">{e(s["code"])}</a>'
            else:
                stamps += f'<span class="stamp" aria-label="{e(s["code"])}: to go">{e(s["code"])}</span>'
        left = g["total"] - g["done"]
        names = ", ".join(s["code"] for s in g["steps"] if not s["badge"])
        word = "certification" if left == 1 else "certifications"
        note = f'<p class="note">{e(g["note"])}</p>' if g.get("note") else ""
        cards += (f'<div class="goal"><h3>{e(g["title"])}</h3><p><b>{g["done"]} of {g["total"]} done.</b> '
                  f'{left} {word} to go: {e(names)}.</p><div class="stamps">{stamps}</div>{note}'
                  f'<p class="note"><a href="{e(g["source"])}">Requirements</a></p></div>')
    return f'<section class="group wrap"><h2>Goals ({len(goals)})</h2>{cards}</section>'


def current(badge, today):
    return not badge.get("expires") or badge["expires"] >= today


def cert_row(b, earned, count=True):
    title = b["name"]
    issued = short(b["issued"]) + " " + b["issued"][:4] if b.get("issued") else "Credly"
    highlight = " owner" if title in earned else ""
    mark = " data-cert" if count else ""
    return (f'<li{mark}><div class="claim">{e(title)}<small>{e(b.get("issuer") or "Credly")}</small></div>'
            f'<a class="stub{highlight}" href="{e(b["url"])}" aria-label="Proof on Credly: {e(title)}">'
            f'<span>Credly</span><span>{issued}</span></a></li>')


def certs_section(badges, earned_titles, today):
    if not badges:
        return ""
    earned = {g["title"] for g in earned_titles}
    now = today.isoformat()
    active = sorted([b for b in badges if current(b, now)], key=lambda b: b["name"] not in earned)
    earlier = [b for b in badges if not current(b, now)]
    more = ""
    if earlier:
        more = (f'<details><summary>{len(earlier)} earlier credentials</summary><ul class="ledger" style="margin-top:10px">'
                f'{"".join(cert_row(b, earned, False) for b in earlier)}</ul></details>')
    return (f'<section class="group wrap"><h2>Credentials ({len(active)})</h2>'
            f'<ul class="ledger">{"".join(cert_row(b, earned) for b in active)}</ul>{more}</section>')


def facts(rows, articles, badges):
    items = [(len(rows), "merged pull requests"), (len({r["repo"] for r in rows}), "projects"),
             (sum(r["kind"] == "owner" for r in rows), "code owner roles")]
    active = sum(current(b, datetime.date.today().isoformat()) for b in badges)
    if active:
        items.append((active, "current credentials"))
    items.append((len(articles), "articles"))
    return '<dl class="facts">' + "".join(f"<div><dt>{k}</dt><dd>{v}</dd></div>" for v, k in items) + "</dl>"


ORG = {"@type": "Organization", "@id": f"{SITE}/#org", "name": "ShowMerit", "url": SITE + "/",
       "logo": SITE + "/favicon.svg", "description": "Lab-tested tech articles and simple explainers. Every claim links to its proof.",
       "sameAs": ["https://www.youtube.com/@showmeritlabs", "https://bsky.app/profile/showmerit.bsky.social",
                  "https://mastodon.social/@showmerit", "https://github.com/Abhimanyu9988/showmerit"]}


def person(profile):
    same = [link["url"] for link in profile["links"]] + ([profile["linkedin_url"]] if profile.get("linkedin_url") else [])
    same += [u for u in profile.get("same_as", []) if u not in same]
    return {"@context": "https://schema.org", "@type": "Person", "@id": f"{SITE}/{profile['slug']}/#person", "name": profile["name"],
            "description": profile["lede"], "url": f"{SITE}/{profile['slug']}/articles/", "sameAs": same}


def faq(body):
    """FAQPage entries from question headings (an <h2> ending in "?") and the paragraph right after each. Two or more, or none."""
    pairs = []
    for q, a in re.findall(r'<h2[^>]*>(.*?\?)</h2>\s*<p>(.*?)</p>', body, re.S):
        q, a = re.sub(r"<[^>]+>", "", q).strip(), re.sub(r"<[^>]+>", "", a).strip()
        if q and a:
            pairs.append({"@type": "Question", "name": q, "acceptedAnswer": {"@type": "Answer", "text": a}})
    return {"@type": "FAQPage", "mainEntity": pairs} if len(pairs) >= 2 else None


def llms(profile, articles, explained=()):
    lines = ["# ShowMerit", "", "> Professional profiles where every claim links to its proof.", "",
             f"## {profile['name']}", "", profile["lede"], "", f"- [Rechecks: labs rerun with the newest versions]({SITE}/{profile['slug']}/rechecks/)", "", "## Articles", ""]
    lines += [f"- [{a['title']}]({SITE}{a['url']}article.md): {a['description']}" for a in articles]
    if explained:
        lines += ["", "## Explained simply", ""]
        lines += [f"- [{x['question']}]({SITE}{x['url']}explained.md): {x['answer']}" for x in explained]
    return "\n".join(lines) + "\n"


def feed(profile, articles):
    items = "".join(
        f"<item><title>{e(a['title'])}</title><link>{SITE}{a['url']}</link><guid>{SITE}{a['url']}</guid>"
        f"<pubDate>{datetime.date.fromisoformat(a['date']).strftime('%a, %d %b %Y')} 12:00:00 GMT</pubDate>"
        f"<description>{e(a['description'])}</description></item>" for a in articles)
    return ('<?xml version="1.0" encoding="UTF-8"?><rss version="2.0"><channel><title>ShowMerit articles</title>'
            f"<link>{SITE}/{profile['slug']}/articles/</link><description>Articles by {e(profile['name'])}</description>"
            f"{items}</channel></rss>\n")


JOIN_HOME = """<section class="block wrap">
<h2>Join the team</h2>
<p class="lead">We test real tech, catch what breaks and tell everyone. Your ideas shape what we test next, and you hear first when something breaks.</p>
<a class="button" href="/join/">Join the team</a>
</section>
"""


def join_page():
    content = f"""<main>
<section class="hero"><div class="wrap">
<h1>Join the <span class="mark">team</span>.</h1>
<p>We test real tech, catch what breaks and tell everyone. Become an official member of the ShowMerit team.</p>
<p id="join-state" class="join-state" aria-live="polite" hidden></p>
</div></section>
<section class="block wrap">
<h2>What members get</h2>
<ol class="steps">
<li><b>Your voice counts</b>Tell us what to test or fix next. We read every note.</li>
<li><b>You hear first</b>When a lab we proved stops working on a newer version, you get what broke and the workaround.</li>
<li><b>Your name on the team</b>Show it on this page, or stay private. Your choice.</li>
</ol>
</section>
<section class="block wrap">
<h2>Join</h2>
<form id="join-form" class="try join" data-api="{JOIN}" autocomplete="on">
<label for="join-email">Email</label>
<div><input id="join-email" name="email" type="email" maxlength="254" required placeholder="you@example.com"></div>
<label for="join-name">Name <span class="note">(optional)</span></label>
<div><input id="join-name" name="name" type="text" maxlength="60" autocomplete="name"></div>
<label class="check"><input id="join-show" name="show_name" type="checkbox"> Show my name on the team page</label>
<label for="join-note">What should we test or fix next? <span class="note">(optional)</span></label>
<div><textarea id="join-note" name="note" maxlength="500" rows="3"></textarea></div>
<div class="trap" aria-hidden="true"><label for="join-website">Leave this empty</label><input id="join-website" name="website" type="text" tabindex="-1" autocomplete="off"></div>
<div><button class="button" type="submit">Join the team</button></div>
<p class="note">We email you once to confirm. We keep your email, name and note only to run the team and send team updates. Leave anytime with one click.</p>
<p id="join-result" class="join-state" aria-live="polite" hidden></p>
</form>
</section>
<section class="block wrap">
<h2>The team</h2>
<p class="lead">Members who chose to show their name.</p>
<ul id="team" class="team"></ul>
</section>
</main>
<script src="/join.js" defer></script>"""
    return page("Join the ShowMerit team", "We test real tech, catch what breaks and tell everyone. Join the team: shape what we test next and hear first when something breaks.",
                "/join/", content)


def load_workshop():
    """The next live session, or None. Its page needs the Join API, because sign-ups go to the team's list."""
    file = ROOT / "data/workshop.json"
    return json.loads(file.read_text()) if JOIN and file.exists() else None


def workshop_page(w, profile):
    over = datetime.datetime.now(datetime.timezone.utc) > datetime.datetime.fromisoformat(w["end"])
    path = f"/workshops/{w['slug']}/"
    sign_up = f"""<section class="block wrap">
<h2>Save your seat</h2>
<form id="workshop-form" class="try join" data-api="{JOIN}" data-label="{e(w['label'])}" autocomplete="on">
<label for="workshop-email">Email</label>
<div><input id="workshop-email" name="email" type="email" maxlength="254" required placeholder="you@example.com"></div>
<label for="workshop-name">Name <span class="note">(optional)</span></label>
<div><input id="workshop-name" name="name" type="text" maxlength="60" autocomplete="name"></div>
<label for="workshop-note">What do you wish Claude Code did for you? <span class="note">(optional)</span></label>
<div><textarea id="workshop-note" name="note" maxlength="400" rows="3"></textarea></div>
<div class="trap" aria-hidden="true"><label for="workshop-website">Leave this empty</label><input id="workshop-website" name="website" type="text" tabindex="-1" autocomplete="off"></div>
<div><button class="button" type="submit">Save my seat</button></div>
<p class="note">This also adds you to the ShowMerit team list. We'll email you once to confirm, then send the meeting link before we start, and team updates after that. Leave anytime with one click.</p>
<p id="workshop-result" class="join-state" aria-live="polite" hidden></p>
</form>
</section>"""
    if over:
        sign_up = f"""<section class="block wrap">
<h2>This session is over</h2>
<p class="lead">You can still build the plugin yourself: <a href="{e(w['starter'])}">the starter</a> has every step. <a href="/join/">Join the team</a> to hear about the next one.</p>
</section>"""
    content = f"""<main>
<section class="hero"><div class="wrap">
<h1>Build your first <span class="mark">Claude Code</span> plugin.</h1>
<p>Bring your laptop. In 45 minutes you'll have a plugin you made yourself, running on your own computer. It's free and online.</p>
<p><b>{e(w['times'])}.</b> <span id="workshop-local" data-start="{e(w['start'])}" hidden></span></p>
</div></section>
<section class="block wrap">
<h2>What you'll make</h2>
<p class="lead">A session diary. Each time you finish in Claude Code, it writes down the folder, the time and the tools Claude used. Type one command and it reads your day back to you.</p>
<ol class="steps">
<li><b>Load it (10 minutes)</b>Name your plugin and see Claude Code pick it up.</li>
<li><b>Add a hook (15 minutes)</b>Save a line by itself every time a session ends.</li>
<li><b>Add a command (10 minutes)</b>Type it and see what you did today.</li>
<li><b>Share it (10 minutes)</b>Set it up so friends can install it, then ask me anything.</li>
</ol>
</section>
<section class="block wrap">
<h2>Before you come</h2>
<p class="lead">You need Claude Code installed and signed in, Node.js 18 or later, and Git. If you've used a terminal before, you're ready. <a href="{e(w['starter'])}">Peek at the starter</a>.</p>
</section>
<section class="block wrap">
<h2>Who's running it</h2>
<p class="lead">I'm {e(profile['name'])}. I built the <a href="/claude/">Claude card</a>, which has its own Claude Code plugin (<a href="https://github.com/Abhimanyu9988/showmerit/tree/main/claude-card">here's the code</a>). I'll build this one live with you.</p>
<p class="note">ShowMerit is independent. This isn't an Anthropic event.</p>
</section>
{sign_up}
</main>
<script src="/workshop.js" defer></script>"""
    schema = {"@context": "https://schema.org", "@type": "Event", "name": w["title"], "startDate": w["start"], "endDate": w["end"],
              "eventAttendanceMode": "https://schema.org/OnlineEventAttendanceMode", "eventStatus": "https://schema.org/EventScheduled",
              "location": {"@type": "VirtualLocation", "url": SITE + path}, "isAccessibleForFree": True,
              "organizer": {"@type": "Organization", "name": "ShowMerit", "url": SITE}}
    return page(f"{w['title']}: free online session, 14 January", "Bring your laptop and leave with a Claude Code plugin you made yourself. Free, online, 45 minutes, Thursday 14 January 2027.",
                path, content, schema=schema)


CLAUDE_CMD = "npx -y github:Abhimanyu9988/showmerit#claude-card"
PLUGIN_CMD = "/plugin install showmerit-card --marketplace Abhimanyu9988/showmerit"


def claude_page():
    """Claude card: a contribution graph of work built with Claude, from public GitHub data read in the visitor's browser."""
    ask = f"Run {CLAUDE_CMD} --yes and give me my ShowMerit card link"
    setup = ("Set up my ShowMerit Claude card. 1) Check that Node.js 18 or later and the GitHub CLI (gh) are installed; "
             "if not, tell me the install command for my computer. 2) Run gh auth status; if I'm not signed in, ask me to run "
             f"gh auth login myself. 3) Run: claude plugin install showmerit-card --marketplace Abhimanyu9988/showmerit "
             f"4) Run: {CLAUDE_CMD} --yes --export and give me my card link. If it finds no claude.ai export, tell me how to get one.")
    content = f"""<main>
<section class="hero"><div class="wrap">
<h1>Show what you build with <span class="mark">Claude</span>.</h1>
<p>Type your GitHub username. Your card shows what you built with Claude, from your commits, with awards for your milestones and links to the proof on GitHub. No install, no login.</p>
<form id="cc-form" class="try" autocomplete="off"><label for="cc-user">GitHub username</label>
<div><input id="cc-user" name="user" type="text" autocapitalize="none" spellcheck="false" maxlength="39" placeholder="your-username" required>
<button class="button" type="submit">See the card</button></div></form>
<p class="note">For username lookups, your browser reads public GitHub data directly. ShowMerit never asks for a password or token. ShowMerit is independent and is not an Anthropic product.</p>
<div id="cc-result" aria-live="polite"></div>
</div></section>
<section class="block wrap">
<h2>How it works</h2>
<ol class="steps">
<li><b>Claude signs its work</b>Claude Code adds a "Co-Authored-By: Claude" line to commits it helps with.</li>
<li><b>GitHub keeps the record</b>The card finds those public commits by your username and draws them day by day.</li>
<li><b>You earn awards</b>Bronze, silver and gold for milestones: commits co-authored by Claude, repos, streaks, active days. Fixed thresholds, not a ranking, each linked to its proof.</li>
</ol>
</section>
<section class="block wrap">
<h2>Add your Claude Code and claude.ai activity</h2>
<p class="lead">GitHub shows what you shipped. Add the rest in Claude Code: more active days, longer streaks, more awards. The plugin keeps your Claude Code work current by itself. For your claude.ai chats, we suggest a fresh export every 2 weeks.</p>
<p><b>Easiest: paste this into Claude Code.</b> It checks what you need, installs the plugin, adds your claude.ai export if you have one and gives you your card link. Needs Claude Code v2.1.292 or later.</p>
<div class="cc-copy cc-big"><code>{e(setup)}</code><button class="button" type="button" data-copy="{e(setup)}">Copy</button></div>
<p class="note">Or step by step:</p>
<ol class="steps">
<li><b>Your commits: nothing to do</b>Read from GitHub by your username, as above.</li>
<li><b>Claude Code: install the plugin once</b>Before you start, you need Claude Code v2.1.275 or later, Node.js 18 or later and the GitHub CLI, signed in once. On a Mac with Homebrew, in Terminal:<div class="cc-copy"><code>brew install node gh</code><button class="button" type="button" data-copy="brew install node gh">Copy</button></div><div class="cc-copy"><code>gh auth login</code><button class="button" type="button" data-copy="gh auth login">Copy</button></div>Then in Claude Code, type:<div class="cc-copy"><code>{e(PLUGIN_CMD)}</code><button class="button" type="button" data-copy="{e(PLUGIN_CMD)}">Copy</button></div>Then publish your card once (the paste above already does this):<div class="cc-copy"><code>/showmerit-card:card</code><button class="button" type="button" data-copy="/showmerit-card:card">Copy</button></div>After that, it counts each session in the background when the session ends and updates your card. It keeps its own tally, so your history stays even after Claude Code deletes old logs.</li>
<li><b>Your claude.ai chats: a fresh export every 2 weeks</b>claude.ai has no way for an app to read your chats, so the official data export is the only route. It takes a few clicks and one download:
<ol class="cc-sub">
<li>In claude.ai on the web or Claude Desktop, open Settings, then Privacy, then Export data.</li>
<li>Open the email from Anthropic and download the zip within 24 hours, while signed in to claude.ai (the link then expires). Leave it in your Downloads folder.</li>
<li>First time only, in Claude Code, type:<div class="cc-copy"><code>/showmerit-card:card export</code><button class="button" type="button" data-copy="/showmerit-card:card export">Copy</button></div></li>
</ol>
After that first time, there is no command to run: at the end of your next Claude Code session, the plugin finds the newer zip in Downloads and adds it to your card by itself. It reads only who sent each message and when, never what was said.</li>
</ol>
<p class="note">Only dates and counts are published, to a public gist on your own GitHub, through the GitHub CLI (<code>gh auth login</code> once). Never your prompts, replies, code or project names. ShowMerit never sees a token. These numbers are self-reported, and the card says so. No dependencies, open source: <a href="https://github.com/Abhimanyu9988/showmerit/blob/main/claude-card/card.mjs">read the code</a>.</p>
<details><summary>No plugin? Ask Claude Code instead</summary>
<div class="cc-copy cc-big"><code>{e(ask)}</code><button class="button" type="button" data-copy="{e(ask)}">Copy</button></div>
<p class="note">This updates the card once. Run it again to refresh, or install the plugin to keep it current.</p>
</details>
</section>
</main>
<script src="/claude.js" defer></script>"""
    return page("Claude card: show what you build with Claude", "A contribution graph of the work Claude helped you build, from your public GitHub commits. Type a username: no install, no login.",
                "/claude/", content)

def explained_home(explained):
    if not explained:
        return ""
    return (f'<section class="block wrap"><h2>Explained simply</h2><p class="lead">Short answers with a one-minute video.</p>'
            f'<ul class="ledger">{"".join(explained_row(x) for x in explained[:4])}</ul>'
            f'<p class="more"><a href="/explained/">All explained</a></p></section>\n')


def home(profile, rows, articles, explained=()):
    picks = sorted(rows, key=lambda r: (r["date"], r["number"]), reverse=True)[:4]   # newest merged work first
    content = f"""<main>
<section class="hero"><div class="wrap">
<h1>A profile where every claim links to its <span class="mark">proof</span>.</h1>
<p>Type your GitHub username and see your merged work, with proof, in seconds. Free for now.</p>
<form id="try-form" class="try" autocomplete="off"><label for="try-user">GitHub username</label>
<div><input id="try-user" name="user" type="text" inputmode="text" autocapitalize="none" spellcheck="false" maxlength="39" placeholder="your-username" required>
<button class="button" type="submit">See my proof</button></div></form>
<p class="note">No sign-up. Nothing is saved. Or <a href="/{profile['slug']}/articles/">read the lab-tested articles</a>.</p>
<div id="try-result" aria-live="polite"></div>
</div></section>
<section class="block wrap">
<h2>Recent open source work</h2>
<p class="lead">{e(profile['name'])}'s recent work. Each item opens the record on GitHub.</p>
<ul class="ledger">{''.join(row(r) for r in picks)}</ul>
</section>
<section class="block wrap">
<h2>How it works</h2>
<ol class="steps">
<li><b>Start with GitHub</b>Your username is enough to see your merged work.</li>
<li><b>Your profile builds itself</b>Your merged work is grouped by project, with no document to maintain.</li>
<li><b>Every line keeps its proof</b>Readers can open the source behind any claim.</li>
</ol>
</section>
{JOIN_HOME if JOIN else ""}{explained_home(explained)}<section class="block wrap">
<h2>Latest articles</h2>
<ul class="ledger" style="margin-top:16px">{''.join(article_row(a) for a in articles[:3])}</ul>
</section>
<section class="closing"><div class="wrap"><h2>See what we tested.</h2><a class="button" href="/{profile['slug']}/articles/">Read the articles</a></div></section>
</main>
<script src="/try.js" defer></script>"""
    return page("ShowMerit: a profile where every claim links to its proof",
                "Add your public links and ShowMerit builds your professional profile, with proof behind every line.",
                "/", content, schema={"@context": "https://schema.org", "@graph": [
                    ORG, {"@type": "WebSite", "@id": f"{SITE}/#site", "name": "ShowMerit", "url": SITE + "/", "publisher": {"@id": f"{SITE}/#org"}}]})


def profile_page(profile, rows, articles, today, badges, goals, earned):
    groups = ""
    for kind, name in GROUPS:
        items = [r for r in rows if r["kind"] == kind]
        if items:
            groups += (f'<section class="group wrap"><h2>{name} ({len(items)})</h2>'
                       f'<ul class="ledger">{"".join(row(r) for r in items)}</ul></section>')
    links = "".join(f'<a href="{e(l["url"])}">{e(l["label"])}</a>' for l in profile["links"])
    content = f"""<main>
<section class="person wrap"><h1>{e(profile['name'])}</h1><p>{e(profile['lede'])}</p>
<div class="links">{links}</div>{facts(rows, articles, badges)}</section>
{chart(rows, today)}
{goals_section(goals)}
{groups}
{certs_section(badges, earned, today)}
<section class="group wrap"><h2>Articles ({len(articles)})</h2>
<ul class="ledger">{''.join(article_row(a) for a in articles)}</ul></section>
</main>"""
    return page(f"{profile['name']} on ShowMerit", profile["lede"], f"/{profile['slug']}/", content, author=profile["name"],
                image=f"/{profile['slug']}/share.png", kind="profile", schema=person(profile))


def articles_page(profile, articles):
    content = f"""<main><section class="person wrap"><h1>Articles</h1>
<p>By {e(profile['name'])}. Lab-tested guides and open source notes.</p></section>
<section class="wrap"><ul class="ledger">{''.join(article_row(a) for a in articles)}</ul></section></main>"""
    return page(f"Articles by {profile['name']}", f"Articles by {profile['name']} on ShowMerit.",
                f"/{profile['slug']}/articles/", content, image=f"/{profile['slug']}/share.png")


def rechecks_page(profile, articles, rechecks, findings):
    """Every published lab is rerun with its own and the newest versions. Findings first, then the latest result per article."""
    by_slug = {a["slug"]: a for a in articles}
    found = "".join(finding_html(f, by_slug.get(f["article"])) for f in findings) or "<p>Nothing has broken yet.</p>"
    rows = []
    for a in articles:
        line = recheck_line(rechecks.get(a["slug"]) or {})
        if line:
            text, run, failed = line
            day = full(recheck_date(rechecks[a["slug"]]))
            rows.append(f'<li><div class="claim"><a href="{a["url"]}">{e(a["title"])}</a><small>{e(text)}</small></div>'
                        f'<a class="stub{" broke" if failed else ""}" href="{e(run)}" aria-label="Last recheck run for {e(a["title"])}, {day}, on GitHub">'
                        f'<span>{"Broke" if failed else "Works"}</span><span>Last run {day}</span><span>View on GitHub</span></a></li>')
    latest = f'<ul class="ledger">{"".join(rows)}</ul>' if rows else "<p>No recheck has run yet.</p>"
    content = f"""<main><section class="person wrap"><h1>Rechecks</h1>
<p>Every lab on ShowMerit is run again on a schedule, with the versions the article used and with the newest ones, so a
reader knows the steps still work. When an upgrade breaks something, it's written up here with the run as proof, and
any issue filed with the project that owns the code.</p></section>
<section class="wrap found-list"><h2>What broke ({len(findings)})</h2>{found}</section>
<section class="wrap found-list"><h2>Latest recheck per article ({len(rows)})</h2>{latest}</section></main>"""
    return page(f"Rechecks by {profile['name']}", "Lab rechecks with the newest versions: what still works, what broke, and the issues filed upstream.",
                f"/{profile['slug']}/rechecks/", content, image=f"/{profile['slug']}/share.png")


def run_box(article):
    if not article.get("lab_url"):
        return ""
    path = article["lab_url"].split("/tree/main/")[1]
    clone = f"git clone https://github.com/Abhimanyu9988/showmerit.git\ncd showmerit/{path}"
    options = ""
    if article.get("laptop_text") and (ROOT / path / "check.sh").is_file():
        # A lab that needs no cloud account: one laptop option, no AWS box.
        options = f'<div><h3>On your laptop</h3><p>{e(article["laptop_text"])}</p><pre><code>{e(clone)}\nbash check.sh</code></pre></div>'
        return f'<section class="run wrap" aria-labelledby="run-title"><h2 id="run-title">Run this yourself</h2><div class="options">{options}</div></section>'
    if (ROOT / path / "check.sh").is_file() and article.get("laptop_check", True):
        options += (f'<div><h3>On your laptop</h3><p>Runs the app with and without the agent on your own machine and counts what the agent reports. Free, needs Docker, jq and Python 3, and took about 2 minutes in our test. '
                    f'It uses no AWS or Splunk.</p><pre><code>{e(clone)}\nbash check.sh</code></pre></div>')
    build = next((m for m in re.findall(r'<h2 id="([^"]+)">', article["body"]) if m.startswith(("build", "how-to-build", "run-it", "reproduce"))), "")
    jump = f'<a href="#{build}">Follow the steps below</a>' if build else "Follow the steps in this article"
    options += (f'<div><h3>On your AWS account</h3><p>The full lab with your own AWS account and Splunk token. {jump}, '
                'then run its clean up step so nothing keeps running.</p>'
                f'<pre><code>{e(clone)}</code></pre></div>')
    return f'<section class="run wrap" aria-labelledby="run-title"><h2 id="run-title">Run this yourself</h2><div class="options">{options}</div></section>'


YOUTUBE_SUB = "https://www.youtube.com/channel/UCu1z1Cm4dTZP9reSdwWHb5Q?sub_confirmation=1"


def follow(profile):
    """The end-of-article line that turns a one-time reader into a follower. LinkedIn shows only when its address is in data/profile.json."""
    ways = [f'<a href="{e(profile["linkedin_url"])}">Follow {e(profile["name"].split()[0])} on LinkedIn</a>'] if profile.get("linkedin_url") else []
    ways.append('<a href="/feed.xml">RSS feed</a>')
    join = (f'<p class="follow join-cta"><b>Join the team:</b> hear first when a lab we proved breaks on a newer version, and tell us what to test next. '
            f'<a class="button" href="/join/">Join the team</a></p>') if JOIN else ""
    youtube = (f'<p class="follow yt-cta"><b>New tech, explained simply:</b> short videos with Cherry, Aru and Tanu. '
               f'<a class="button" href="{YOUTUBE_SUB}">Subscribe on YouTube</a></p>')
    return f'<p class="follow">Get the next lab-tested article: {" · ".join(ways)}</p>{youtube}{join}'


def explained_row(x):
    return (f'<li><div class="claim"><a href="{x["url"]}">{e(x["question"])}</a><small>{e(x["answer"])}</small></div>'
            f'<a class="stub" href="{x["url"]}" aria-label="Read: {e(x["question"])}"><span>Explained</span><span>Video + answer</span></a></li>')


def explained_index(explained):
    content = f"""<main><section class="person wrap"><h1>Explained simply</h1>
<p>Short answers to tech questions, each with a one-minute video. Where we ran a lab on the topic, the page links it.</p></section>
<section class="wrap"><ul class="ledger">{''.join(explained_row(x) for x in explained)}</ul>
<p class="follow yt-cta"><b>Watch them all on YouTube:</b> <a class="button" href="{YOUTUBE_SUB}">Subscribe on YouTube</a></p></section></main>"""
    return page("Tech explained simply: short answers with a one-minute video", "Short answers to tech questions like "
                + " ".join(x["question"] for x in explained[:3]) + " Each comes with a one-minute video and its sources.",
                "/explained/", content, schema={"@context": "https://schema.org", "@type": "CollectionPage", "name": "Explained simply",
                "url": SITE + "/explained/", "publisher": ORG,
                "hasPart": [{"@type": "WebPage", "name": x["question"], "url": SITE + x["url"]} for x in explained]})


def explained_page(profile, x, by_slug):
    related = [by_slug[s] for s in x.get("related", []) if s in by_slug]
    labs = (f'<section class="next wrap"><h2>Tested in our labs</h2><ul class="ledger">{"".join(article_row(a) for a in related)}</ul></section>'
            if related else "")
    sources = "".join(f'<li><a href="{e(s["url"])}">{e(s["title"])}</a></li>' for s in x.get("sources", []))
    content = f"""<main><section class="head"><div class="wrap">
<div><h1>{e(x['question'])}</h1><p class="desc answer">{e(x['answer'])}</p></div>
<div class="ticket"><b><a href="/explained/">Explained simply</a></b><span>Updated {full(x['date'])}</span></div></div></section>
<article class="prose wrap">{video_html(x['video'], x['video_title'])}{x['body']}
<h2>Sources</h2><ul class="sources">{sources}</ul></article>
{labs}<section class="next wrap"><p class="more"><a href="/explained/">More tech explained simply</a></p>{follow(profile)}</section></main>
<script src="/video.js" defer></script>"""
    web = {"@type": "WebPage", "@id": SITE + x["url"], "name": x["title"], "description": x["description"], "url": SITE + x["url"],
           "datePublished": x["date"], "dateModified": x["date"], "inLanguage": "en", "isAccessibleForFree": True, "publisher": ORG,
           "about": x["question"], "citation": [s["url"] for s in x.get("sources", [])]}
    crumbs = {"@type": "BreadcrumbList", "itemListElement": [
        {"@type": "ListItem", "position": 1, "name": "ShowMerit", "item": SITE + "/"},
        {"@type": "ListItem", "position": 2, "name": "Explained", "item": SITE + "/explained/"},
        {"@type": "ListItem", "position": 3, "name": x["question"], "item": SITE + x["url"]}]}
    video = video_schema(x["video"], x["video_title"], x["answer"], x["video_date"])
    graph = [web, crumbs, video] + ([faq(x["body"])] if faq(x["body"]) else [])
    return page(x["title"], x["description"], x["url"], content, schema={"@context": "https://schema.org", "@graph": graph})

def article_page(profile, article, others, rechecks=None, findings=None):
    ticket = [f'<b><a href="/{profile["slug"]}/articles/">{e(profile["name"])}</a></b>', f'<span>Published {full(article["date"])}</span>',
              f'<span>{article["minutes"]} min read</span>']
    if article.get("region"):
        ticket.append(f'<span>Tested in {e(article["region"])}</span>')
    if article.get("lab_url"):
        ticket.append(f'<a href="{e(article["lab_url"])}">Lab code</a>')
    if article.get("evidence_url"):
        ticket.append(f'<a href="{e(article["evidence_url"])}">Lab evidence</a>')
    mine = [f for f in findings or [] if f["article"] == article["slug"]]
    found = (f'<section class="found wrap"><h2>What a recheck found</h2>{"".join(finding_html(f) for f in mine)}'
             f'<p class="more"><a href="/{profile["slug"]}/rechecks/">All rechecks</a></p></section>') if mine else ""
    line = recheck_html((rechecks or {}).get(article["slug"]))
    if mine:                                       # the cause is written up below, so the line points there
        line = line.replace(", investigating", ", see what a recheck found below")
    content = f"""<main><section class="head"><div class="wrap">
<div><h1>{e(article['title'])}</h1><p class="desc">{e(article['description'])}</p>{line}</div>
<div class="ticket">{''.join(ticket)}</div></div></section>
{found}
<article class="prose wrap">{article['body']}</article>
{run_box(article)}
<section class="next wrap"><h2>Read next</h2><ul class="ledger">{article_row(others[0])}</ul>
<p class="more"><a href="/{profile['slug']}/articles/">All articles</a></p>
{follow(profile)}</section></main>"""
    modified = recheck_date((rechecks or {}).get(article["slug"]) or {}) or article["date"]
    tech = {"@type": "TechArticle", "headline": article["title"], "description": article["description"],
            "datePublished": article["date"], "dateModified": max(modified, article["date"]), "image": SITE + article["share"],
            "url": SITE + article["url"], "mainEntityOfPage": SITE + article["url"], "author": person(profile),
            "publisher": ORG, "inLanguage": "en", "isAccessibleForFree": True, "keywords": ", ".join(article.get("tags", []))}
    crumbs = {"@type": "BreadcrumbList", "itemListElement": [
        {"@type": "ListItem", "position": 1, "name": "ShowMerit", "item": SITE + "/"},
        {"@type": "ListItem", "position": 2, "name": "Articles", "item": f"{SITE}/{profile['slug']}/articles/"},
        {"@type": "ListItem", "position": 3, "name": article["title"], "item": SITE + article["url"]}]}
    schema = {"@context": "https://schema.org", "@graph": [tech, crumbs] + ([faq(article["body"])] if faq(article["body"]) else [])}
    return page(article["title"], article["description"], article["url"], content, image=article["share"], kind="article", schema=schema,
                author=profile["name"], published=article["date"])


def write(path, text):
    target = OUT / path.lstrip("/") / "index.html" if path.endswith("/") else OUT / path.lstrip("/")
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_text(text)


def relative(text, depth):
    """For a preview in a sub-folder: turn root-absolute links into relative ones that name index.html."""
    up = "../" * depth

    def fix(match):
        attr, url = match.group(1), match.group(2)
        if url.endswith("/"):
            url += "index.html"
        return f'{attr}="{up}{url.lstrip("/")}"'

    return re.sub(r'\b(href|src)="(/(?!/)[^"]*)"', fix, text)


def main():
    profile = json.loads((ROOT / "data/profile.json").read_text())
    today = datetime.date.today()
    rows = load_contributions(profile)
    articles = load_articles(profile)
    rechecks = load_rechecks()
    findings = load_findings()
    shutil.rmtree(OUT, ignore_errors=True)
    shutil.copytree(ROOT / "static", OUT)
    slug = profile["slug"]
    explained = load_explained()
    write("/", home(profile, rows, articles, explained))
    badges = load_badges()
    goals, earned = load_goals(profile, badges)
    print(f"Goals: {[(g['title'], g['done'], g['total']) for g in goals]}. Earned: {[g['title'] for g in earned]}")
    # Profile page taken down (Abhi, 10 Dec 2026): the old address forwards to the articles and stays out of search.
    write(f"/{slug}/", f'<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="robots" content="noindex">'
                       f'<link rel="canonical" href="{SITE}/{slug}/articles/"><meta http-equiv="refresh" content="0; url=/{slug}/articles/">'
                       f'<title>Moved</title></head><body><a href="/{slug}/articles/">Articles</a></body></html>')
    write(f"/{slug}/articles/", articles_page(profile, articles))
    write(f"/{slug}/rechecks/", rechecks_page(profile, articles, rechecks, findings))
    write(f"/{slug}/verified/", verified_page(profile, load_verified()))   # test page: not in the nav or sitemap yet
    for i, article in enumerate(articles):
        write(article["url"], article_page(profile, article, articles[(i + 1) % len(articles):] + articles, rechecks, findings))
        source = frontmatter.load(ROOT / "content" / slug / "articles" / f"{article['slug']}.md")
        write(article["url"] + "article.md", f"# {article['title']}\n\n{article['description']}\n\nBy {profile['name']}. "
              f"Published {article['date']}. Page: {SITE}{article['url']}\n\n{source.content}")
    write("/404.html", page("Page not found", "This page isn't on ShowMerit.", "/404.html",
                            '<main><section class="person wrap"><h1>Not here</h1><p>This page isn\'t on ShowMerit. '
                            f'<a href="/{slug}/articles/">See the articles</a>.</p></section></main>'))
    by_slug = {a["slug"]: a for a in articles}
    missing = [(x["slug"], r) for x in explained for r in x.get("related", []) if r not in by_slug]
    if missing:
        raise SystemExit(f"explained pages link articles that don't exist: {missing}")
    write("/explained/", explained_index(explained))
    for x in explained:
        write(x["url"], explained_page(profile, x, by_slug))
        write(x["url"] + "explained.md", f"# {x['question']}\n\n{x['answer']}\n\nShowMerit. Updated {x['date']}. Page: {SITE}{x['url']}\n"
              f"Video: https://www.youtube.com/shorts/{x['video']}\n\n{x['source']}\n\n## Sources\n\n"
              + "".join(f"- [{src['title']}]({src['url']})\n" for src in x.get("sources", [])))
    write("/claude/", claude_page())
    pinned = ROOT / "data/claude-pinned.json"
    if pinned.exists():                     # the pinned card's data, refreshed daily by tools/refresh.py
        (OUT / "claude/pinned.json").write_text(pinned.read_text())
    if JOIN:
        write("/join/", join_page())
    workshop = load_workshop()
    if workshop:
        write(f"/workshops/{workshop['slug']}/", workshop_page(workshop, profile))
    write("/llms.txt", llms(profile, articles, explained))
    write("/feed.xml", feed(profile, articles))
    urls = [("/", today.isoformat()), (f"/{slug}/articles/", articles[0]["date"]),
            (f"/{slug}/rechecks/", max([f["date"] for f in findings] + [articles[0]["date"]]))]
    urls += [(a["url"], a["date"]) for a in articles]
    urls += [("/explained/", max(x["date"] for x in explained))] if explained else []
    urls += [(x["url"], x["date"]) for x in explained]
    urls += [("/claude/", today.isoformat())]
    urls += [("/join/", today.isoformat())] if JOIN else []
    urls += [(f"/workshops/{workshop['slug']}/", today.isoformat())] if workshop else []
    sitemap = "".join(f"<url><loc>{SITE}{u}</loc><lastmod>{d}</lastmod></url>" for u, d in urls)
    write("/sitemap.xml", f'<?xml version="1.0" encoding="UTF-8"?><urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">{sitemap}</urlset>\n')
    write(f"/{INDEXNOW_KEY}.txt", INDEXNOW_KEY)
    write("/robots.txt", f"User-agent: *\nAllow: /\nSitemap: {SITE}/sitemap.xml\n")
    if PREVIEW:
        for file in OUT.rglob("*.html"):
            depth = len(file.relative_to(OUT).parts) - 1
            text = re.sub(r'<script data-goatcounter.*?</script>\n', "", file.read_text())
            file.write_text(relative(text, depth))


if __name__ == "__main__":
    main()
