"""Build the ShowMerit site from data/ and content/ into _site/. Links are root-absolute unless --preview is set."""
import base64
import datetime
import hashlib
import html
import json
import pathlib
import re
import shutil
import sys
from zoneinfo import ZoneInfo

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
e = html.escape


def short(date):
    return f"{MONTHS[int(date[5:7]) - 1]} {int(date[8:])}"


def full(date):
    return f"{int(date[8:])} {MONTHS[int(date[5:7]) - 1]} {date[:4]}"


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
    """Plain-language answer pages (content/explained/<slug>.md). `video` is optional; `video_long: true` for a 16:9 video."""
    pages = []
    for path in sorted((ROOT / "content" / "explained").glob("*.md")):
        post = frontmatter.load(path)
        if post.get("video") and not VIDEO_ID.fullmatch(str(post["video"])):
            raise SystemExit(f"{path.name}: video must be a YouTube video id")
        if any(not str(src.get("url", "")).startswith("https://") for src in post.get("sources", [])):
            raise SystemExit(f"{path.name}: every source needs an https:// link")
        body = markdown.markdown(post.content, extensions=["fenced_code", "tables", "sane_lists", "toc"])
        updated = str(post.get("updated", post["date"]))          # the day the page's text last changed; set it with every edit
        if not re.fullmatch(r"\d{4}-\d{2}-\d{2}", updated) or not str(post["date"]) <= updated <= datetime.datetime.now(ZoneInfo("Europe/Brussels")).date().isoformat():
            raise SystemExit(f"{path.name}: updated must be a day from the publish date up to today")
        pages.append({**post.metadata, "slug": path.stem, "body": body, "source": post.content, "date": str(post["date"]), "updated": updated,
                      "video_date": str(post.get("video_date", "")), "url": f"/explained/{path.stem}/"})
    return sorted(pages, key=lambda x: x["question"].lower())


def watch_url(vid, long=False):
    return f"https://www.youtube.com/watch?v={vid}" if long else f"https://www.youtube.com/shorts/{vid}"


def video_html(vid, title, long=False):
    """A click-to-play YouTube player: only a thumbnail image (sent without a referrer) until the reader clicks, then a youtube-nocookie player."""
    return (f'<figure class="video{" wide" if long else ""}"><a class="play" href="{watch_url(vid, long)}" data-video="{vid}" '
            f'aria-label="Play the video: {e(title)}"><img src="https://i.ytimg.com/vi/{vid}/hqdefault.jpg" alt="" '
            f'width="480" height="360" loading="lazy" referrerpolicy="no-referrer"><span>Play the video</span></a>'
            f'<figcaption>{e(title)} (ShowMerit Labs on YouTube)</figcaption></figure>')


def upload_time(day):
    """Google wants a full date, time and time zone for a video. We keep only the day, so this is the start of that day in Brussels."""
    d = datetime.date.fromisoformat(str(day))
    return datetime.datetime(d.year, d.month, d.day, tzinfo=ZoneInfo("Europe/Brussels")).isoformat()


def video_schema(vid, title, description, uploaded, long=False):
    return {"@type": "VideoObject", "name": title, "description": description,
            "thumbnailUrl": f"https://i.ytimg.com/vi/{vid}/hqdefault.jpg", "uploadDate": upload_time(uploaded),
            "embedUrl": f"https://www.youtube-nocookie.com/embed/{vid}", "url": watch_url(vid, long),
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
        newest, newest_failed = "Nothing it pins has a newer release." if p["versions"] else "The check found no pinned version to update.", False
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
    """Our labs copied into verified-labs/ and checked the way any user's repo would be. The main page counts these lines."""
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
week against the newest releases of what it uses. A failed check runs a second time from a clean start, so "Broke" means it failed twice in a row. Each line links to the run that produced it.</p></section>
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


ISSUE_PROOF = re.compile(r"https://github\.com/Abhimanyu9988/[\w./-]+")
ISSUES_PATH = "/issues-found/"
REPORTED = {"us": "We reported it", "others": "Someone had already reported it", "backport": "Someone had already reported it, and we asked for the fix in 2.x"}


def load_issues_found():
    """Problems our tests found in other projects (data/issues-found.json). One without a proof link of ours and a link to
    the project's own issue or pull request is left out, so the count can't include an unproven line."""
    try:
        listed = json.loads((ROOT / "data/issues-found.json").read_text()).get("found") or []
    except (OSError, ValueError, AttributeError):
        return []
    try:
        upstream = json.loads((ROOT / "data/upstream.json").read_text())
        upstream = upstream if isinstance(upstream, dict) else {}
    except (OSError, ValueError):
        upstream = {}
    out = []
    for f in listed:
        if not isinstance(f, dict) or not all(isinstance(f.get(k), str) and f[k] for k in ("id", "project", "date", "title", "what", "seen")) \
                or not re.fullmatch(r"\d{4}-\d{2}-\d{2}", f["date"]) or f.get("reported_by") not in REPORTED:
            continue
        proof, links = f.get("proof") or [], f.get("upstream") or []
        if not proof or not links or not all(ISSUE_PROOF.fullmatch(p["url"]) for p in proof) or not all(FINDING_LINK.fullmatch(u["url"]) for u in links):
            continue
        out.append({**f, "fixed": f.get("fixed") is True or upstream.get(f.get("track"), {}).get("done") is True})
    return sorted(out, key=lambda f: f["date"], reverse=True)


def issue_counts(issues):
    """'7 issues found: 2 fixed, 5 open.' The main page and the list page both use this, so they can't disagree."""
    fixed = sum(f["fixed"] for f in issues)
    return f"{len(issues)} issue{'s' if len(issues) != 1 else ''} found: {fixed} fixed by the project, {len(issues) - fixed} still open"


def issues_page(profile, issues, by_slug):
    """Every problem our tests found in someone else's software or docs, with our proof and the project's own thread."""
    blocks = []
    for f in issues:
        state = "Fixed by the project" if f["fixed"] else "Open"
        who = REPORTED[f["reported_by"]]
        article = by_slug.get(f.get("article"))
        links = [f'<a href="{e(p["url"])}">{e(p["label"])}</a>' for p in f["proof"] + f["upstream"]] + \
                ([f'<a href="{article["url"]}">The full guide</a>'] if article else [])
        blocks.append(f'<div class="finding issue" id="{e(f["id"])}"><h3>{e(f["title"])}</h3>'
                      f'<p class="when">{e(f["project"])}, {full(f["date"])}. <span class="status">{state}</span>. {who}.</p>'
                      f'<p>{e(f["what"])}</p><p><b>Seen</b> {e(f["seen"])}.</p>'
                      + (f'<p><b>What to do</b> {e(f["help"])}</p>' if f.get("help") else "")
                      + f'<p class="proof">{" · ".join(links)}</p></div>')
    content = f"""<main><section class="person wrap"><h1>Issues we found</h1>
<p>We follow official guides and rerun our own labs all the time. When something doesn't do what its docs say, we run it
again to be sure, tell the project if nobody has yet, and list it here with the proof.</p>
<p class="tally">{issue_counts(issues)}.</p></section>
<section class="wrap found-list"><h2>The list ({len(issues)})</h2>{"".join(blocks)}
<p class="more"><a href="/labs/">See every lab</a> · <a href="/{profile['slug']}/verified/">See the Sunday checks</a></p></section></main>"""
    return page("Issues we found by testing | ShowMerit", f"Problems our tests found in Kubernetes, AWS and OpenTelemetry tools and docs, with the run and the project's own thread. {issue_counts(issues)}.",
                ISSUES_PATH, content)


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
        if newest:                                  # the article's versions can be missing: that run couldn't be tested
            both = [r["versions"] for r in (article, newest) if r]
            return f"Rechecked {day}: works with {version_text(*both)}{where}", free["run"], False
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
<link rel="icon" href="/favicon.svg?v=3" type="image/svg+xml"><link rel="apple-touch-icon" href="/logo.png?v=2">
<link rel="stylesheet" href="/style.css">
<script data-goatcounter="{GOATCOUNTER}" async src="https://gc.zgo.at/count.js"></script>
</head><body>
<header class="bar"><div class="wrap"><a class="brand" href="/">ShowMerit</a>
<nav><a href="/news/">News</a><a href="/labs/">Labs</a><a href="/abhimanyu/articles/">Articles</a><a href="/explained/">Explained</a><a href="/issues-found/">Issues</a><a href="/claude/">Claude</a>{'<a href="/join/">Join</a>' if JOIN else ''}</nav></div></header>
{content}
<footer><div class="wrap"><span>ShowMerit. Tested, with the run to show for it.</span><span>Free for now.</span></div></footer>
</body></html>
"""


LOGOS = json.loads((ROOT / "data/logos.json").read_text())
# The products a tag stands for, most specific first: a guide without a picture of its own shows up to two of these.
TAG_LOGOS = {"argo-cd": "argo", "terraform": "terraform", "claude": "claude", "bitcoin": "bitcoin", "docker": "docker", "envoy-gateway": "envoyproxy",
             "ingress-nginx": "nginx", "sqs": "sqs", "postgresql": "postgresql", "prometheus": "prometheus", "java": "java", "python": "python",
             "eks": "eks", "kubernetes": "kubernetes", "opentelemetry": "opentelemetry", "splunk": "splunk"}
TOPICS = (("Kubernetes", ("kubernetes", "eks")), ("AWS", ("aws", "sqs")), ("OpenTelemetry", ("opentelemetry",)))


def picture(a, big=False):
    """The guide's own lab picture (a result or a real screen), or the logos of the products it tests."""
    if a.get("keep_share_image"):
        return f'<img src="{a["share"]}" alt="" width="1200" height="630"{"" if big else ' loading="lazy"'}>'
    found = [LOGOS[logo] for tag, logo in TAG_LOGOS.items() if tag in a.get("tags", [])][:2]
    return '<span class="logos">' + "".join(f'<svg width="48" height="48" viewBox="0 0 24 24" aria-hidden="true"><path fill="{x["color"]}" d="{x["path"]}"/></svg>' for x in found) + "</span>"


def card(a, kind="card"):
    return (f'<li class="{kind}"><a href="{a["url"]}"><span class="pic">{picture(a, kind == "story")}</span>'
            f'<span class="words"><b>{e(a["title"])}</b>' + (f'<span class="about">{e(a["description"])}</span>' if kind == "story" else "")
            + f'<small>{short(a["date"])}</small></span></a></li>')


def article_row(a):
    return (f'<li><div class="claim"><a href="{a["url"]}">{e(a["title"])}</a></div>'
            f'<a class="stub" href="{a["url"]}" aria-label="Read: {e(a["title"])}">'
            f'<span>{short(a["date"])}, {a["minutes"]} min read</span></a></li>')


def read_next(article, articles):
    """The article under "Read next": the one named in `read_next`, else the next older one."""
    if "read_next" not in article:
        return articles[(articles.index(article) + 1) % len(articles)]
    found = [a for a in articles if a["slug"] == article["read_next"] and a is not article]
    if not found:
        raise SystemExit(f'{article["slug"]}: read_next names {article["read_next"]}, which is not another live article')
    return found[0]


def counted(row):
    """Count a click on "Read next" in GoatCounter, like its page counts: no cookie, nothing about the reader."""
    return row.replace("<a ", '<a data-goatcounter-click="read-next" ')


ORG = {"@type": "Organization", "@id": f"{SITE}/#org", "name": "ShowMerit", "url": SITE + "/",
       "logo": SITE + "/logo.png", "description": "Tech guides run in a real lab before they are published. Lab results link to their run.",
       "sameAs": ["https://www.youtube.com/@showmeritlabs", "https://bsky.app/profile/showmerit.bsky.social",
                  "https://mastodon.social/@showmerit", "https://github.com/Abhimanyu9988/showmerit"]}


def person(profile):
    same = [link["url"] for link in profile["links"]] + ([profile["linkedin_url"]] if profile.get("linkedin_url") else [])
    same += [u for u in profile.get("same_as", []) if u not in same]
    return {"@context": "https://schema.org", "@type": "Person", "@id": f"{SITE}/{profile['slug']}/#person", "name": profile["name"],
            "url": f"{SITE}/{profile['slug']}/articles/", "sameAs": same}


def faq(body):
    """FAQPage entries from question headings (an <h2> ending in "?") and the paragraph right after each. Two or more, or none."""
    pairs = []
    for q, a in re.findall(r'<h2[^>]*>((?:(?!</h2>).)*\?)</h2>\s*<p>(.*?)</p>', body, re.S):
        q, a = re.sub(r"<[^>]+>", "", q).strip(), re.sub(r"<[^>]+>", "", a).strip()
        if q and a:
            pairs.append({"@type": "Question", "name": q, "acceptedAnswer": {"@type": "Answer", "text": a}})
    return {"@type": "FAQPage", "mainEntity": pairs} if len(pairs) >= 2 else None


def llms(profile, articles, explained=()):
    lines = ["# ShowMerit", "", "> Enough with outdated docs. ShowMerit runs its guides in a real lab and links the run.", "",
             f"- [Labs: what happened when we ran it, with the run and the files]({SITE}{LABS_PATH})", "", "## Articles", ""]
    lines += [f"- [{a['title']}]({SITE}{a['url']}article.md): {a['description']}" for a in articles]
    lines += ["", "## Tools", "", f"- [Kubernetes 1.38 removed feature gates: the full list and a config check]({SITE}{GATES_PATH}): "
              "every feature gate that 1.37.4 knows and 1.38.0 doesn't, from a lab run twice."]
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


FIXES_PATH = "/fixed-yet/"


def load_fix_alerts():
    """The bugs readers can wait for, from articles' front matter and data/fix-alerts.json (tools/fix_alerts.py)."""
    sys.path.insert(0, str(ROOT / "tools"))
    import fix_alerts
    return fix_alerts.load()


def fix_form(a):
    """One bug's sign-up: one email when the official fix is out, nothing else."""
    if a.get("fixed"):
        return (f'<div class="fix-alert"><p>The fix is out since {full(a["fixed"]["date"])}. '
                f'<a href="{e(a["fixed"].get("url") or a["url"])}">See the release</a></p></div>')
    if not JOIN:
        return ""
    i = f'fix-{a["id"]}'
    return f"""<div class="fix-alert"><form class="try join fix-form" data-api="{JOIN}" data-topic="{e(a['id'])}" autocomplete="on">
<label for="{i}">Email me when the fix is out</label>
<div><input id="{i}" name="email" type="email" maxlength="254" required placeholder="you@example.com"><button class="button" type="submit">Tell me</button></div>
<div class="trap" aria-hidden="true"><label for="{i}-website">Leave this empty</label><input id="{i}-website" name="website" type="text" tabindex="-1" autocomplete="off"></div>
<p class="note">We're waiting for {e(a['waiting_for'])}. You confirm once and get that one email. Then we delete your address, unless you've joined the team.</p>
</form><p class="join-state" aria-live="polite" hidden></p></div>"""


def fix_box(a):
    """The box next to an article's text: what's broken, the project's own link, and the sign-up."""
    state = "Fixed" if a.get("fixed") else "Not fixed yet"
    return (f'<aside class="fix-box" aria-label="{state}"><p class="state">{state}</p><p class="bug">{e(a["name"])}. '
            f'<a href="{e(a["url"])}">{e(a["url_label"])}</a></p>{fix_form(a)}</aside>')


def with_boxes(body, boxes):
    """The article's HTML with its boxes after the intro. CSS moves them into a column on the right when there's room."""
    if not boxes:
        return body
    heads = [m.start() for m in re.finditer(r"<h2\b", body)]
    cut = next((h for h in heads if body[:h].strip()), len(body))
    return f'<div class="part">{body[:cut]}</div><div class="boxes">{boxes}</div><div class="part">{body[cut:]}</div>'


def fixes_page(alerts):
    blocks = "".join(f'<div class="finding issue" id="{e(a["id"])}"><h3>{e(a["title"])}</h3>'
                     f'<p class="when"><span class="status">{"Fixed" if a.get("fixed") else "Not fixed yet"}</span>. <a href="{e(a["url"])}">{e(a["url_label"])}</a>'
                     + "".join(f' · <a href="{e(x["url"])}">What to do until then</a>' for x in a["articles"][:1]) + f"</p>{fix_form(a)}</div>" for a in alerts)
    content = f"""<main><section class="person wrap"><h1>Fixed yet?</h1>
<p>Some bugs are public before there's an update for them. Leave your email and we'll tell you when the real fix is out.</p>
<p id="fix-state" class="join-state" aria-live="polite" hidden></p></section>
<section class="wrap found-list"><h2>We're watching</h2>{blocks}</section></main>
<script src="/fixes.js" defer></script>"""
    return page("Fixed yet? One email when the real fix is out | ShowMerit", "Waiting for an official fix, like the one for Dirty Wrap on Ubuntu? Leave your email and get one message when it's out.",
                FIXES_PATH, content)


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

def mark_row(title, url, note, run, day, works):
    """One guide in the main page's recheck column: what happened when its lab ran again, its title, and the run."""
    word, rest = ("Held up", note.removeprefix("Held up")) if works else ("Broke", note.removeprefix("Broke"))
    return (f'<li class="{"works" if works else "broke"}"><a href="{url}">{e(title)}</a>'
            f'<p><b>{word}</b>{e(rest)} <a class="run-link" href="{e(run)}" aria-label="See the run from {day}: {e(title)}">See the run</a></p></li>')


def sheet(profile, articles, verified, findings, issues=()):
    """The main page's proof: what broke and isn't confirmed fixed, then the newest articles whose lab
    held up in the weekly check. The line under it counts the same results /verified/ lists, so the two always agree."""
    by_slug = {a["slug"]: a for a in articles}
    rows, shown = [], set()
    for f in findings:                              # written-up breaks first
        if f["status"] != "fixed" and f["article"] in by_slug and len(rows) < 2:
            a = by_slug[f["article"]]
            shown.add(a["slug"])
            rows.append(mark_row(a["title"], a["url"], f"Broke on {full(f['date'])}. {f['what']}", f["run"], full(f["date"]), False))
    checked = [(a, verified[a["slug"]], verified_line(verified[a["slug"]])) for a in articles if a["slug"] in verified and a["slug"] not in shown]
    for a, rec, line in checked:                    # then a break the weekly check found, before anyone wrote it up
        if line and line[0] == "Broke" and len(rows) < 3:
            rows.append(mark_row(a["title"], a["url"], f"Broke in the check of {full(rec['date'])}.", rec["run"], full(rec["date"]), False))
    for a, rec, line in checked:
        if line and line[0] == "Works" and len(rows) < 4:
            rows.append(mark_row(a["title"], a["url"], f"Held up on {full(rec['date'])}.", rec["run"], full(rec["date"]), True))
    lines = [(verified_line(r), r["date"]) for r in verified.values()]
    words = [(line[0], day) for line, day in lines if line]
    if not rows and not words:
        return ""
    count = f'<p class="issues-count"><a href="{ISSUES_PATH}">{issue_counts(issues)}</a></p>' if issues else ""
    if words:
        parts = [f"{n} {text}" for n, text in ((sum(w == "Works" for w, _ in words), "held up"), (sum(w == "Broke" for w, _ in words), "broke"),
                                               (sum(w == "Not run" for w, _ in words), "gave no result")) if n]
        count += (f'<p class="tally">{len(words)} labs have a Sunday check. Latest results, {full(max(d for _, d in words))}: {", ".join(parts)}. '
                 f'<a href="/{profile["slug"]}/verified/">See every check</a></p>')
    return f'<aside class="results"><h2>We ran them again</h2><ul>{"".join(rows)}</ul>{count}</aside>'


def home(profile, articles, explained, verified, findings, issues=(), labs=()):
    """Laid out like the big testing and how-to sites: search first, then the newest guide, what held up, and topics."""
    guides = [a for a in articles if a.get("lab_url")]
    used = {a["slug"] for a in guides[:5]}
    topics = ""
    for name, tags in TOPICS:
        picks = [a for a in guides if a["slug"] not in used and any(x in tags for x in a.get("tags", []))][:4]
        used |= {a["slug"] for a in picks}
        topics += f'<section class="topic wrap" id="{name.lower()}"><h2>{name}</h2><ul class="cards">{"".join(map(card, picks))}</ul></section>\n'
    videos = "".join(f'<li class="card"><a href="{x["url"]}"><span class="pic"><img src="https://i.ytimg.com/vi/{x["video"]}/hqdefault.jpg" alt="" width="480" height="360" '
                     f'loading="lazy" referrerpolicy="no-referrer"></span><span class="words"><b>{e(x["question"])}</b><small>Video and short answer</small></span></a></li>' for x in [x for x in explained if x.get("video")][:4])
    content = f"""<main>
<section class="top"><div class="wrap"><h1>Enough with outdated docs.</h1>
<p>We run every guide in a real lab and show you the run.</p>
<form class="search" action="/{profile['slug']}/articles/" role="search"><label for="q">Search the guides</label>
<input id="q" type="search" autocomplete="off" placeholder="Search {len(guides)} tested guides"><ul id="found" aria-live="polite"></ul></form>
<p class="jump"><a href="/labs/">Labs</a> {" ".join(f'<a href="#{name.lower()}">{name}</a>' for name, _ in TOPICS)} <a href="/explained/">Explained simply</a></p></div></section>
<div class="front wrap"><section><h2>Latest</h2><ul class="latest">{card(guides[0], "story")}{"".join(card(a, "side") for a in guides[1:5])}</ul></section>
{sheet(profile, articles, verified, findings, issues)}</div>
<section class="topic wrap" id="labs"><h2>New from the lab</h2><ul class="ledger labs">{"".join(lab_row(x) for x in [x for x in labs if not x.get("article")][:4])}</ul>
<p class="more"><a href="/labs/">See all {len(labs)} labs</a></p></section>
{topics}<section class="topic wrap"><h2>Explained simply</h2><ul class="cards">{videos}</ul></section>
<section class="topic wrap asking"><h2>Which doc let you down?</h2><p>Tell us the guide that wasted your evening and it may be the next one we test. <a class="button" href="/join/">Tell us</a></p></section>
</main><script src="/search.js" defer></script>"""
    return page("Tested Kubernetes, AWS and OpenTelemetry guides | ShowMerit",
                "Enough with outdated docs. Kubernetes, AWS and OpenTelemetry guides run in a real lab, with the run linked. See what held up and what broke.",
                "/", content, schema={"@context": "https://schema.org", "@graph": [
                    ORG, {"@type": "WebSite", "@id": f"{SITE}/#site", "name": "ShowMerit", "url": SITE + "/", "publisher": {"@id": f"{SITE}/#org"}}]})


def articles_page(profile, articles):
    content = f"""<main><section class="person wrap"><h1>Articles</h1>
<p>By {e(profile['name'])}. Lab-tested guides and open source notes.</p></section>
<section class="wrap"><ul class="ledger">{''.join(article_row(a) for a in articles)}</ul></section></main>"""
    return page(f"Articles by {profile['name']}", f"Articles by {profile['name']} on ShowMerit.",
                f"/{profile['slug']}/articles/", content, image=f"/{profile['slug']}/share.png")


LABS_PATH = "/labs/"
LAB_TREE = "https://github.com/Abhimanyu9988/showmerit/tree/main/labs/"
LAB_RUN = re.compile(r"https://github\.com/Abhimanyu9988/(?:showmerit|Abhimanyu9988\.github\.io)/actions/runs/\d+")
LAB_TOPICS = (("ai", "AI tools"), ("guides", "Official guides, followed word for word"), ("security", "Fixes and upgrades"),
              ("kubernetes", "Kubernetes"), ("aws", "AWS"), ("otel", "OpenTelemetry and Splunk"), ("other", "More"))
# An article's lab goes under the first of these it is tagged with.
ARTICLE_TOPIC = (("ai", ("claude", "chatgpt", "openai", "llm", "ai")), ("otel", ("opentelemetry", "splunk", "prometheus")),
                 ("aws", ("aws", "sqs", "ecs", "terraform", "aws-emulator")), ("kubernetes", ("kubernetes", "eks", "argo-cd", "helm", "ingress-nginx")))


def load_labs(articles, rechecks, verified):
    """Every finished lab, newest first: the ones in data/labs.json, and each article's lab with its latest check."""
    out = []
    for x in json.loads((ROOT / "data/labs.json").read_text())["labs"]:
        if x["topic"] not in dict(LAB_TOPICS) or not (ROOT / "labs" / x["lab"] / "README.md").is_file() or not LAB_RUN.fullmatch(x["run"]):
            raise SystemExit(f"data/labs.json: {x['lab']} needs a known topic, a folder in labs/ and its run")
        out.append({**x, "url": LAB_TREE + x["lab"], "stub": (x["run"], "Tested", x["date"], False)})
    for a in articles:
        if not a.get("lab_url"):
            continue
        tags = a.get("tags", [])
        topic = "security" if a["slug"].startswith(("php-", "circleci-", "helm-4")) else next((t for t, names in ARTICLE_TOPIC if any(n in tags for n in names)), "other")
        checks, line = [], recheck_line(rechecks.get(a["slug"]) or {})
        if line:
            checks.append((recheck_date(rechecks[a["slug"]]), line[1], line[2]))
        rec = verified.get(a["slug"])
        sunday = verified_line(rec) if rec else None
        if sunday and sunday[0] != "Not run":
            checks.append((rec["date"], rec["run"], sunday[2]))
        last = max([c for c in checks if c[2]] or checks, default=None)      # a failed latest check is never hidden behind another one that passed
        stub = (last[1], "Broke" if last[2] else "Works", last[0], last[2]) if last else None
        out.append({"lab": a["lab_url"].rstrip("/").split("/")[-1], "topic": topic, "date": a["date"], "title": a["title"], "result": a["description"],
                    "url": a["lab_url"], "article": a["url"], "stub": stub})
    return sorted(out, key=lambda x: x["date"], reverse=True)


def lab_row(x):
    links = (f'<a href="{x["article"]}">Read the article</a> · ' if x.get("article") else "") + f'<a href="{e(x["url"])}">Run it yourself</a>'
    if x["stub"]:
        run, word, day, broke = x["stub"]
        stub = (f'<a class="stub{" broke" if broke else ""}" href="{e(run)}" aria-label="See the run from {full(day)}: {e(x["title"])}">'
                f'<span>{word}</span><span>{full(day)}</span><span>See the run</span></a>')
    else:
        stub = f'<a class="stub" href="{x["article"]}" aria-label="Read: {e(x["title"])}"><span>Tested</span><span>{full(x["date"])}</span><span>Proof in the article</span></a>'
    return f'<li id="{e(x["lab"])}"><div class="claim">{e(x["title"])}<small>{e(x["result"])}</small><small class="do">{links}</small></div>{stub}</li>'


def labs_page(profile, labs, articles, findings):
    """Every lab in one place, by topic. The old Rechecks page lives here now: the latest check per lab, and what broke."""
    by_slug = {a["slug"]: a for a in articles}
    parts, jump = "", []
    for key, name in LAB_TOPICS:
        rows = [lab_row(x) for x in labs if x["topic"] == key]
        if rows:
            jump.append(f'<a href="#{key}">{name.split(",")[0]}</a>')
            parts += f'<section class="wrap found-list" id="{key}"><h2>{name} ({len(rows)})</h2><ul class="ledger labs">{"".join(rows)}</ul></section>'
    found = "".join(finding_html(f, by_slug.get(f["article"])) for f in findings) or "<p>Nothing to show right now.</p>"
    content = f"""<main><section class="person wrap"><h1>Labs</h1>
<p>{len(labs)} things we ran for real. Each one says what happened, links the proof and links the files, so you can try it yourself.</p>
<p class="jump">{" ".join(jump)}</p></section>
{parts}
<section class="wrap found-list" id="what-broke"><h2>What broke ({len(findings)})</h2>
<p>We run many article labs again with newer versions. Breaks we've written up are listed here.</p>{found}
<p class="more"><a href="/{profile['slug']}/verified/">See the Sunday checks</a> · <a href="{ISSUES_PATH}">Issues we found in other projects</a></p></section></main>"""
    return page("Labs: AI tools, Kubernetes, AWS and OpenTelemetry, tested | ShowMerit",
                "What happened when we ran it: Claude Code, ChatGPT, MCP servers, Kubernetes, AWS and official guides, with the run and the files.", LABS_PATH, content)


NEWS_PATH = "/news/"
LAZY = ' loading="lazy"'
EMPLOYER = ("Cisco", "Splunk")          # a story about them says so (Abhi works there)
EMPLOYER_LINE = "I work at Splunk, part of Cisco. Views are my own."


def load_news():
    """Daily news, newest day first: one file per day in data/news. Every story links the maker's own page."""
    days = []
    for file in sorted((ROOT / "data/news").glob("*.json"), reverse=True):
        day = json.loads(file.read_text())
        if day["date"] != file.stem or not day["stories"]:
            raise SystemExit(f"{file.name}: the date must match the file name and there must be a story")
        for x in day["stories"]:
            if not all(x.get(k) for k in ("company", "title", "what", "why", "source")) or not x.get("url", "").startswith("https://"):
                raise SystemExit(f"{file.name}: a story needs company, title, what, why, source and an https url: {x.get('title')}")
            if bool(x.get("tested")) != bool(x.get("run")) or (x.get("run") and not LAB_RUN.fullmatch(x["run"])):
                raise SystemExit(f"{file.name}: tested needs its run, and a run needs what was tested: {x['title']}")
            if bool(x.get("image")) != bool(x.get("image_from")) or (x.get("image") and not (ROOT / "static" / x["image"].lstrip("/")).is_file()):
                raise SystemExit(f"{file.name}: a picture needs its file in static/news and image_from, the site it shows: {x['title']}")
        days.append(day)
    return days


def news_story(x, lead=False):
    """One story as a news card: picture of the maker's own page, headline, what happened, what to do, official source."""
    dated = f' <span>{full(x["source_date"])}</span>' if x.get("source_date") else ""
    test = (f'<p class="proof">Tested by us. {e(x["tested"])} <a href="{e(x["run"])}">See the run</a></p>' if x.get("run")
            else '<p class="proof">Not tested by us.</p>')
    note = f"<p><small>{EMPLOYER_LINE}</small></p>" if x["company"] in EMPLOYER else ""
    url = e(x["url"])
    inside = (f'<img src="{e(x["image"])}" width="1000" height="525" alt="{e(x["company"])}: screenshot of {e(x["image_from"])}"{"" if lead else LAZY}>'
              if x.get("image") else f'<span class="news-name">{e(x["company"])}</span>')
    credit = f'<p class="news-credit">Picture: {e(x["image_from"])}</p>' if x.get("image") else ""
    return (f'<article class="news-story{" news-top" if lead else ""}"><div class="news-pic"><a class="pic" href="{url}" tabindex="-1" aria-hidden="true">{inside}</a>{credit}</div>'
            f'<div class="news-text"><p class="news-who">{e(x["company"])}{dated}</p><h3><a href="{url}">{e(x["title"])}</a></h3><p>{e(x["what"])}</p>'
            f'<p><strong>For you:</strong> {e(x["why"])}</p><p class="news-source">Official source: <a href="{url}">{e(x["source"])}</a></p>{test}{note}</div></article>')


def news_page(days):
    parts = "".join(f'<section class="wrap news-day" id="{d["date"]}"><h2>{full(d["date"])} ({len(d["stories"])})</h2><div class="news-grid">'
                    f'{"".join(news_story(x, i == 0) for i, x in enumerate(d["stories"]))}</div></section>' for d in days)
    content = f"""<main><section class="person wrap"><h1>News</h1>
<p>The few AI, cloud and Linux stories worth your time, each linking the maker's own page.</p></section>
{parts}</main>"""
    return page("AI and cloud news, from the makers' own pages | ShowMerit",
                "Short daily news on AI, AWS, Kubernetes and OpenTelemetry, with the maker's own page for every story and our test where we ran one.", NEWS_PATH, content)


def moved(to, name):
    """An old address that forwards to its new page and stays out of search."""
    return (f'<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="robots" content="noindex"><link rel="canonical" href="{SITE}{to}">'
            f'<meta http-equiv="refresh" content="0; url={to}"><title>Moved</title></head><body><a href="{to}">{name}</a></body></html>')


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
    youtube = (f'<p class="follow yt-cta"><b>AI tools, tested:</b> we run the test first, then make the video. '
               f'<a class="button" href="{YOUTUBE_SUB}">Subscribe on YouTube</a></p>')
    return f'<p class="follow">Get the next lab-tested article: {" · ".join(ways)}</p>{youtube}{join}'


def ticks(text):
    """An Explained page's short answer: `code` shown as code, nothing else changes."""
    return re.sub(r"`([^`]+)`", r"<code>\1</code>", e(text))


def explained_row(x):
    return (f'<li class="plain"><div class="claim"><a href="{x["url"]}">{e(x["question"])}</a><small>{ticks(x["answer"])}</small></div></li>')


def explained_index(explained):
    content = f"""<main><section class="person wrap"><h1>Explained simply</h1>
<p>Short answers to tech questions, some with a video. Where we ran a lab on the topic, the page links it.</p></section>
<section class="wrap"><ul class="ledger">{''.join(explained_row(x) for x in explained)}</ul>
<p class="follow yt-cta"><b>Watch them all on YouTube:</b> <a class="button" href="{YOUTUBE_SUB}">Subscribe on YouTube</a></p></section></main>"""
    return page("Tech explained simply: short answers with sources", "Short answers to tech questions like "
                + " ".join(x["question"] for x in explained[:3]) + " Each comes with its sources.",
                "/explained/", content, schema={"@context": "https://schema.org", "@type": "CollectionPage", "name": "Explained simply",
                "url": SITE + "/explained/", "publisher": ORG,
                "hasPart": [{"@type": "WebPage", "name": x["question"], "url": SITE + x["url"]} for x in explained]})


def dates_line(x):
    """Published, and Updated only when the text changed later. The same days go into the schema and the sitemap."""
    return f"Published {full(x['date'])}" + (f" · Updated {full(x['updated'])}" if x["updated"] != x["date"] else "")


def explained_page(profile, x, by_slug):
    related = [by_slug[s] for s in x.get("related", []) if s in by_slug]
    labs = (f'<section class="next wrap"><h2>Tested in our labs</h2><ul class="ledger">{"".join(article_row(a) for a in related)}</ul></section>'
            if related else "")
    sources = "".join(f'<li><a href="{e(s["url"])}">{e(s["title"])}</a></li>' for s in x.get("sources", []))
    content = f"""<main><section class="head"><div class="wrap">
<div><h1>{e(x['question'])}</h1><p class="desc answer">{ticks(x['answer'])}</p></div>
<div class="ticket"><b><a href="/explained/">Explained simply</a></b><span>{dates_line(x)}</span></div></div></section>
<article class="prose wrap">{video_html(x['video'], x['video_title'], x.get('video_long')) if x.get('video') else ''}{x['body']}
<h2>Sources</h2><ul class="sources">{sources}</ul></article>
{labs}<section class="next wrap"><p class="more"><a href="/explained/">More tech explained simply</a></p>{follow(profile)}</section></main>
<script src="/video.js" defer></script>"""
    web = {"@type": "WebPage", "@id": SITE + x["url"], "name": x["title"], "description": x["description"], "url": SITE + x["url"],
           "datePublished": x["date"], "dateModified": x["updated"], "inLanguage": "en", "isAccessibleForFree": True, "publisher": ORG,
           "about": x["question"], "citation": [s["url"] for s in x.get("sources", [])]}
    crumbs = {"@type": "BreadcrumbList", "itemListElement": [
        {"@type": "ListItem", "position": 1, "name": "ShowMerit", "item": SITE + "/"},
        {"@type": "ListItem", "position": 2, "name": "Explained", "item": SITE + "/explained/"},
        {"@type": "ListItem", "position": 3, "name": x["question"], "item": SITE + x["url"]}]}
    video = [video_schema(x["video"], x["video_title"], x["answer"], x["video_date"], x.get("video_long"))] if x.get("video") else []
    graph = [web, crumbs] + video + ([faq(x["body"])] if faq(x["body"]) else [])
    return page(x["title"], x["description"], x["url"], content, schema={"@context": "https://schema.org", "@graph": graph})

GATES_PATH = "/tools/kubernetes-1-38-feature-gates/"
GATES_DAY = "2026-12-17"
GATES_LAB = "labs/kubernetes-1-38-upgrade-checks-rc-1-vs-1-37"
GATES_RUN = "https://github.com/Abhimanyu9988/showmerit/actions/runs/49888269019"


def load_gates():
    """[(name, stage, on)] for the feature gates Kubernetes 1.38.0 no longer knows, from the lab's evidence. Both runs and
    both components must have the same list, or the build stops."""
    base = ROOT / GATES_LAB / "evidence/v1.38.0"
    lists = [(base / run / f"gates-removed-{part}.txt").read_text().split() for run in ("run1", "run2") for part in ("apiserver", "kubelet")]
    if not lists[0] or any(found != lists[0] for found in lists):
        raise SystemExit("feature gate page: the lab's lists of removed gates are empty or differ")
    old = dict((name, (stage or "GA", on == "1")) for name, stage, on in
               (line.split("\t") for line in (base / "run1/old-apiserver-gates.tsv").read_text().splitlines()))
    return [(name, *old[name]) for name in lists[0]]


def gates_page(gates):
    """Every feature gate Kubernetes 1.38 removed, and a box that looks for them in a pasted config, in the browser."""
    n, article = len(gates), "/abhimanyu/articles/kubernetes-1-38-upgrade-checks-rc-1-vs-1-37/"
    stage = {"GA": "GA", "DEPRECATED": "Deprecated", "ALPHA": "Alpha"}
    rows = "".join(f'<tr id="{e(name)}"><td><code>{e(name)}</code></td><td>{stage[s]}</td><td>{"on" if on else "off"}</td></tr>' for name, s, on in gates)
    ga = sum(s == "GA" for _, s, _ in gates)
    answer = (f"Kubernetes 1.38.0 no longer knows {n} feature gates that Kubernetes 1.37.4 knew. Leave one in your config and you can get "
              "\"unrecognized feature gate\". Paste a kubelet, kubeadm or kind config to see which of them it names, and on which line.")
    body = f"""<h2 id="list">The {n} removed feature gates</h2>
<p>Stage and setting on our Kubernetes 1.37.4 cluster with no gates configured, read from the kube-apiserver. {ga} of the {n} were GA.</p>
<div class="tablewrap"><table id="gates"><thead><tr><th>Feature gate</th><th>Stage on 1.37.4</th><th>Setting on 1.37.4</th></tr></thead><tbody>{rows}</tbody></table></div>
<h2 id="error">What does "unrecognized feature gate" mean?</h2>
<p>The config names a feature gate that this version doesn't know. In our lab, the same kind config with <code>AggregatedDiscoveryRemoveBetaType: true</code> came up on 1.37.4. On 1.38.0 the kubelet panicked with that error and the cluster was never created.</p>
<h2 id="fix">How do I fix "unrecognized feature gate" on Kubernetes 1.38?</h2>
<p>Take the name out of your <code>featureGates:</code> block or <code>--feature-gates</code> flag before you upgrade. In our lab, the same 1.38.0 setup with no <code>featureGates:</code> block came up fine. Setting the gate to <code>false</code> instead isn't something we tested.</p>
<h2 id="eks">Does this affect Amazon EKS?</h2>
<p>We didn't test a managed service. AWS changed its own EKS node setup code on 25 November 2026: it <a href="https://github.com/awslabs/amazon-eks-ami/pull/2899">stopped setting <code>DynamicResourceAllocation</code></a> for Kubernetes 1.38 and later, because the 1.38 kubelet exits with the same error.</p>
<h2 id="source">Where the list comes from</h2>
<p>We ran Kubernetes 1.37.4 and 1.38.0 on kind on 16 December 2026, twice, and compared the gates each version lists. Both runs gave the same {n} names, on the kube-apiserver and the kubelet. <a href="{GATES_RUN}">See the run</a>, the <a href="https://github.com/Abhimanyu9988/showmerit/tree/main/{GATES_LAB}/evidence/v1.38.0">raw lists</a>, or read <a href="{article}">what else changed in our 1.38 upgrade checks</a>.</p>"""
    content = f"""<main data-count="{GOATCOUNTER}"><section class="head"><div class="wrap">
<div><h1>Which feature gates did Kubernetes 1.38 remove?</h1><p class="desc answer">{e(answer)}</p></div>
<div class="ticket"><b>Tested on kind</b><span>Updated {full(GATES_DAY)}</span><a href="{GATES_RUN}">See the run</a></div></div></section>
<section class="wrap gatebox"><label for="config">Your config</label>
<textarea id="config" rows="9" autocomplete="off" autocapitalize="none" spellcheck="false" placeholder="featureGates:&#10;  NodeSwap: true"></textarea>
<button id="gate-check" class="button" type="button">Check for removed gates</button>
<div id="gate-result" aria-live="polite"></div>
<p class="note">Your config never leaves your browser. It is checked on this page and not saved.</p>
<p class="note">The check looks for names, nothing else. We tried one leftover gate, <code>AggregatedDiscoveryRemoveBetaType</code>, not the other {n - 1}. Gates that were removed in earlier versions aren't in the list.</p></section>
<article class="prose wrap">{body}</article></main>
<script src="/gates.js" defer></script>"""
    title = f"Kubernetes 1.38 Removed Feature Gates: All {n} Names and a Config Check"
    about = f"All {n} feature gates Kubernetes 1.38 removed, from a lab run twice. Paste your config to find leftovers that cause \"unrecognized feature gate\"."
    crumbs = {"@type": "BreadcrumbList", "itemListElement": [
        {"@type": "ListItem", "position": 1, "name": "ShowMerit", "item": SITE + "/"},
        {"@type": "ListItem", "position": 2, "name": "Kubernetes 1.38 removed feature gates", "item": SITE + GATES_PATH}]}
    web = {"@type": "WebPage", "@id": SITE + GATES_PATH, "name": title, "description": about, "url": SITE + GATES_PATH,
           "datePublished": GATES_DAY, "dateModified": GATES_DAY, "inLanguage": "en", "isAccessibleForFree": True, "publisher": ORG}
    made = page(title, about, GATES_PATH, content, image=GATES_PATH + "share.png", schema={"@context": "https://schema.org", "@graph": [web, crumbs, faq(body)]})
    # People paste configs here, so no outside script may run on this page: GoatCounter's is left out (gates.js counts the
    # visit with one image request), and the browser is told to allow our own scripts only and no other connections.
    made, gone = re.subn(r'<script data-goatcounter="[^"]*" async src="[^"]*"></script>\n', "", made)
    inline = re.findall(r"<script>(.*?)</script>", made, re.S)
    if gone != 1 or len(inline) != 1:
        raise SystemExit("feature gate page: the page template's scripts changed, so its safety rules need another look")
    allowed = base64.b64encode(hashlib.sha256(inline[0].encode()).digest()).decode()
    policy = (f"default-src 'none'; script-src 'self' 'sha256-{allowed}'; style-src 'self'; font-src 'self'; "
              f"img-src 'self' {GOATCOUNTER}; connect-src 'none'; form-action 'none'; base-uri 'none'")
    return made.replace('<meta charset="utf-8">', f'<meta charset="utf-8"><meta http-equiv="Content-Security-Policy" content="{policy}">', 1)


def article_page(profile, article, following, rechecks=None, findings=None):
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
             f'<p class="more"><a href="/labs/#what-broke">All labs that broke</a></p></section>') if mine else ""
    boxes = "".join(fix_box(a) for a in load_fix_alerts() if article["slug"] in [x["slug"] for x in a["articles"]])
    line = recheck_html((rechecks or {}).get(article["slug"]))
    if mine:                                       # the cause is written up below, so the line points there
        line = line.replace(", investigating", ", see what a recheck found below")
    content = f"""<main><section class="head"><div class="wrap">
<div><h1>{e(article['title'])}</h1><p class="desc">{e(article['description'])}</p>{line}</div>
<div class="ticket">{''.join(ticket)}</div></div></section>
{found}
<article class="prose wrap{' boxed' if boxes else ''}">{with_boxes(article['body'], boxes)}</article>
{'<script src="/fixes.js" defer></script>' if boxes else ''}
{run_box(article)}
<section class="next wrap"><h2>Read next</h2><ul class="ledger">{counted(article_row(following))}</ul>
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


def versioned(text):
    """Give our own style and script files a new address whenever they change (/style.css?v=1a2b3c4d), so a browser never
    puts the copy it kept from an older visit on a newer page."""
    def stamp(match):
        file = ROOT / "static" / match[2]
        return f'{match[1]}/{match[2]}?v={hashlib.sha1(file.read_bytes()).hexdigest()[:8]}"' if file.is_file() else match[0]
    return re.sub(r'((?:href|src)=")/([a-z-]+\.(?:css|js))"', stamp, text)


def write(path, text):
    target = OUT / path.lstrip("/") / "index.html" if path.endswith("/") else OUT / path.lstrip("/")
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_text(versioned(text))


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
    verified = load_verified()
    articles = load_articles(profile)
    rechecks = load_rechecks()
    findings, issues = load_findings(), load_issues_found()
    labs = load_labs(articles, rechecks, verified)
    news = load_news()
    shutil.rmtree(OUT, ignore_errors=True)
    shutil.copytree(ROOT / "static", OUT)
    slug = profile["slug"]
    explained = load_explained()
    (OUT / "search.json").write_text(json.dumps([{"t": a["title"], "u": a["url"], "d": short(a["date"]), "w": " ".join(a.get("tags", [])) + " " + str(a.get("description", ""))} for a in articles if a.get("lab_url")]
        + [{"t": x["question"], "u": x["url"], "d": "Explained", "w": x["answer"]} for x in explained]
        + [{"t": x["title"], "u": f"{LABS_PATH}#{x['lab']}", "d": "Lab", "w": x["result"]} for x in labs if not x.get("article")]
        + [{"t": "Kubernetes 1.38 removed feature gates: check your config", "u": GATES_PATH, "d": "Tool", "w": "unrecognized feature gate kubelet kubeadm kind upgrade"}], ensure_ascii=False))
    write("/", home(profile, articles, explained, verified, findings, issues, labs))
    # Profile page taken down (Abhi, 10 Dec 2026): the old address forwards to the articles and stays out of search.
    write(f"/{slug}/", moved(f"/{slug}/articles/", "Articles"))
    write(f"/{slug}/articles/", articles_page(profile, articles))
    write(LABS_PATH, labs_page(profile, labs, articles, findings))
    write(NEWS_PATH, news_page(news))
    write(f"/{slug}/rechecks/", moved(LABS_PATH, "Labs"))       # folded into /labs/ (22 Dec 2026)
    write(f"/{slug}/verified/", verified_page(profile, verified))
    for article in articles:
        write(article["url"], article_page(profile, article, read_next(article, articles), rechecks, findings))
        source = frontmatter.load(ROOT / "content" / slug / "articles" / f"{article['slug']}.md")
        write(article["url"] + "article.md", f"# {article['title']}\n\n{article['description']}\n\nBy {profile['name']}. "
              f"Published {article['date']}. Page: {SITE}{article['url']}\n\n{source.content}")
    missing_page = page("Page not found", "This page isn't on ShowMerit.", "/404.html",
                        '<main><section class="person wrap"><h1>Not here</h1><p>This page isn\'t on ShowMerit. '
                        f'<a href="/{slug}/articles/">See the articles</a>.</p></section></main>')
    # Count a miss as /404/<address tried>. Without this, count.js uses the canonical link and every miss is "/404.html".
    tag = "<script data-goatcounter="
    if missing_page.count(tag) != 1:
        raise SystemExit("404 page: the analytics tag moved, so misses wouldn't show their address")
    write("/404.html", missing_page.replace(
        tag, '<meta name="robots" content="noindex"><script>window.goatcounter = {path: "/404" + location.pathname};</script>\n' + tag))
    by_slug = {a["slug"]: a for a in articles}
    write(ISSUES_PATH, issues_page(profile, issues, by_slug))
    missing = [(x["slug"], r) for x in explained for r in x.get("related", []) if r not in by_slug]
    if missing:
        raise SystemExit(f"explained pages link articles that don't exist: {missing}")
    write("/explained/", explained_index(explained))
    for x in explained:
        write(x["url"], explained_page(profile, x, by_slug))
        write(x["url"] + "explained.md", f"# {x['question']}\n\n{x['answer']}\n\nShowMerit. Published {x['date']}, updated {x['updated']}. Page: {SITE}{x['url']}\n"
              + (f"Video: {watch_url(x['video'], x.get('video_long'))}\n\n" if x.get("video") else "\n") + f"{x['source']}\n\n## Sources\n\n"
              + "".join(f"- [{src['title']}]({src['url']})\n" for src in x.get("sources", [])))
    gates = load_gates()
    write(GATES_PATH, gates_page(gates))
    write("/claude/", claude_page())
    pinned = ROOT / "data/claude-pinned.json"
    if pinned.exists():                     # the pinned card's data, refreshed daily by tools/refresh.py
        (OUT / "claude/pinned.json").write_text(pinned.read_text())
    if JOIN:
        write("/join/", join_page())
        alerts = load_fix_alerts()              # /fixed-yet/ is where a confirm link lands; readers sign up in the articles
        write(FIXES_PATH, fixes_page(alerts).replace("<title>", '<meta name="robots" content="noindex"><title>', 1))
        (OUT / "fixed-yet/topics.json").write_text(json.dumps([a["id"] for a in alerts if not a.get("fixed")]))   # join/app.py reads this
    write("/llms.txt", llms(profile, articles, explained))
    write("/feed.xml", feed(profile, articles))
    urls = [(f"/{slug}/articles/", articles[0]["date"]),
            (LABS_PATH, max([f["date"] for f in findings] + [x["date"] for x in labs]))]
    urls += [(NEWS_PATH, news[0]["date"])]
    urls += [(f"/{slug}/verified/", max(r["date"] for r in verified.values()))] if verified else []
    urls += [(a["url"], max(recheck_date(rechecks.get(a["slug"]) or {}) or a["date"], a["date"])) for a in articles]   # same day as its dateModified
    urls += [("/explained/", max(x["updated"] for x in explained))] if explained else []
    urls += [(x["url"], x["updated"]) for x in explained]
    urls += [(ISSUES_PATH, max(f["date"] for f in issues))] if issues else []
    urls += [(GATES_PATH, GATES_DAY)]
    urls = [("/", max(d for _, d in urls))] + urls          # the main page shows the newest of the pages above
    urls += [("/claude/", None)]                             # no lastmod: a build day isn't a change (Google trusts lastmod only if it's accurate)
    urls += [("/join/", None)] if JOIN else []
    sitemap = "".join(f"<url><loc>{SITE}{u}</loc>" + (f"<lastmod>{d}</lastmod>" if d else "") + "</url>" for u, d in urls)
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
