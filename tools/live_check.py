"""Weekly check of everything ShowMerit runs, from outside (branch check/services; team-admin tasks/service-check.md).

Run on a GitHub runner: workflow live-check, ref check/services. It changes nothing and signs nobody up: the sign-up API is
only called with the hidden bot field filled in, a broken email or a made-up link, which all stop before anything is stored
or emailed. Plain requests only, so no page view is counted.

Lines start with OK, WARN or FAIL, and the last one counts them. The run stays green with a FAIL in it, because a red run
sends Abhi a phone push: read the RESULT line, not the colour."""
import concurrent.futures
import datetime
import html
import json
import os
import re
import socket
import ssl
import time
import urllib.error
import urllib.parse
import urllib.request

HOST = "showmerit.com"
SITE = f"https://{HOST}"
AGENT = {"User-Agent": "service-check"}
NOW = datetime.datetime.now(datetime.timezone.utc)
counts = {"OK": 0, "WARN": 0, "FAIL": 0}


class Stay(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args):
        return None


def get(url, method="GET", body=None, headers=None, follow=True, tries=3):
    """(status, final url, headers, text). Status 0 means no answer."""
    opener = urllib.request.build_opener() if follow else urllib.request.build_opener(Stay)
    for attempt in range(tries):
        try:
            request = urllib.request.Request(url, method=method, data=body, headers={**AGENT, **(headers or {})})
            with opener.open(request, timeout=25) as answer:
                return answer.status, answer.url, answer.headers, answer.read(6_000_000).decode("utf-8", "replace")
        except urllib.error.HTTPError as error:
            if error.code < 500 or attempt == tries - 1:
                return error.code, url, error.headers, error.read(100_000).decode("utf-8", "replace")
        except Exception as error:
            if attempt == tries - 1:
                return 0, url, {}, f"{type(error).__name__}: {error}"
        time.sleep(3 * (attempt + 1))


def say(level, what, detail=""):
    counts[level] += 1
    print(f"{level:4} {what}{': ' + str(detail) if detail else ''}", flush=True)


def want(good, what, detail="", otherwise="FAIL"):
    say("OK" if good else otherwise, what, detail)
    return good


def guard(title, check):
    print(f"\n== {title}", flush=True)
    try:
        check()
    except Exception as error:   # one broken check must not hide the others
        say("FAIL", f"{title} could not be checked", f"{type(error).__name__}: {error}")


def certificate():
    for host in (HOST, f"www.{HOST}"):
        try:
            with socket.create_connection((host, 443), timeout=15) as raw:
                with ssl.create_default_context().wrap_socket(raw, server_hostname=host) as tls:
                    ends = datetime.datetime.fromtimestamp(ssl.cert_time_to_seconds(tls.getpeercert()["notAfter"]), datetime.timezone.utc)
            days = (ends - NOW).days
            say("OK" if days > 21 else "WARN" if days > 7 else "FAIL", f"certificate {host}", f"{days} days left, until {ends:%Y-%m-%d}")
        except OSError as error:
            say("FAIL", f"certificate {host}", error)
    for url in (f"http://{HOST}/", f"https://www.{HOST}/"):
        status, final, _, _ = get(url)
        want(status == 200 and final == f"{SITE}/", f"{url} lands on the site", f"{status} {final}")


def domain():
    status, _, _, text = get(f"https://rdap.verisign.com/com/v1/domain/{HOST}")
    if status != 200:
        return say("WARN", "domain expiry not readable", status)
    ends = next(e["eventDate"] for e in json.loads(text)["events"] if e["eventAction"] == "expiration")
    days = (datetime.datetime.fromisoformat(ends.replace("Z", "+00:00")) - NOW).days
    say("OK" if days > 60 else "WARN" if days > 14 else "FAIL", f"domain {HOST}", f"{days} days left, until {ends[:10]}")


def dns():
    def look(name, kind):
        status, _, _, text = get(f"https://dns.google/resolve?name={name}&type={kind}")
        return [a["data"] for a in json.loads(text).get("Answer", [])] if status == 200 else None
    for name, kind, has, why in ((HOST, "A", "185.199.", "site"), (f"www.{HOST}", "CNAME", "github.io", "www"),
                                 (f"resend._domainkey.{HOST}", "TXT", "p=", "email signing"),
                                 (f"send.{HOST}", "MX", "amazonses.com", "email bounces"),
                                 (f"send.{HOST}", "TXT", "spf1", "email sender")):
        found = look(name, kind)
        if found is None:
            say("WARN", f"DNS {why} not readable", name)
        else:
            want(any(has in f for f in found), f"DNS {why} ({kind} {name})", "" if found else "no record")
    found = look(f"_dmarc.{HOST}", "TXT")
    want(bool(found), "DNS DMARC record", "; ".join(found or []) or "none, so big mail providers may trust our email less", "WARN")


def pages_setting():
    request = {"Authorization": f"Bearer {os.environ['GITHUB_TOKEN']}", "Accept": "application/vnd.github+json"}
    status, _, _, text = get(f"https://api.github.com/repos/{os.environ['GITHUB_REPOSITORY']}/pages", headers=request)
    if status != 200:
        return say("WARN", "GitHub Pages setting not readable", status)
    found = json.loads(text)
    want(found.get("cname") == HOST and found.get("https_enforced"), "GitHub Pages",
         f"status {found.get('status')}, {found.get('cname')}, HTTPS enforced {found.get('https_enforced')}")


def site():
    status, _, _, text = get(f"{SITE}/sitemap.xml")
    pages = re.findall(r"<loc>([^<]+)</loc>", text)
    if not want(status == 200 and pages, "sitemap", f"{status}, {len(pages)} pages"):
        return
    with concurrent.futures.ThreadPoolExecutor(8) as pool:
        answers = dict(zip(pages, pool.map(get, pages)))
    bad = [f"{u} {a[0]}" for u, a in answers.items() if a[0] != 200]
    want(not bad, "every page in the sitemap answers", ", ".join(bad) or f"{len(pages)} of {len(pages)}")
    # The feature gate page loads no outside script on purpose (people paste configs there); gates.js counts its visits itself.
    lost = [u for u, a in answers.items() if a[0] == 200 and "data-goatcounter" not in a[3] and "/gates.js" not in a[3]]
    want(not lost, "visitor counter on every page", ", ".join(lost))
    ours, others = {}, {}
    for page, (code, final, _, body) in answers.items():
        if code != 200:
            continue
        body = re.sub(r"(?s)(<(pre|code|script)\b[^>]*>).*?</\2>", r"\1", body)      # links inside examples aren't links
        for link in re.findall(r"""<[^>]*?\s(?:href|src)=["']([^"']+)["']""", body):
            url = urllib.parse.urljoin(final, html.unescape(link)).split("#")[0]
            if not url.startswith("http"):
                continue
            host = urllib.parse.urlsplit(url).hostname or ""
            (ours if host == HOST else others).setdefault(url, page)
    ours = {u: p for u, p in ours.items() if u not in answers}
    with concurrent.futures.ThreadPoolExecutor(8) as pool:
        codes = dict(zip(ours, pool.map(lambda u: get(u)[0], ours)))
    bad = [f"{u} {codes[u]} (on {ours[u]})" for u in ours if codes[u] != 200]
    want(not bad, "our own links, pictures, scripts and files", "; ".join(bad) or f"{len(ours)} of {len(ours)}")
    with concurrent.futures.ThreadPoolExecutor(6) as pool:
        codes = dict(zip(others, pool.map(lambda u: get(u, tries=2)[0], others)))
    gone = [u for u in others if codes[u] in (404, 410)]
    for url in gone:
        say("WARN", "link to someone else's page is gone", f"{url} (on {others[url]})")
    odd = [f"{codes[u]} {u}" for u in others if codes[u] not in (200, 404, 410)]
    say("OK", "links to other sites", f"{len(others)} tried, {len(gone)} gone, {len(odd)} refused the robot or didn't answer")
    for line in odd:
        print("       not judged:", line)


def files():
    status, _, _, text = get(f"{SITE}/feed.xml")
    want(status == 200 and "<item>" in text, "RSS feed", f"{status}, {text.count('<item>')} articles")
    for path, has in (("/robots.txt", "Sitemap:"), ("/llms.txt", HOST)):
        status, _, _, text = get(SITE + path)
        want(status == 200 and has in text, path, status)
    for path in ("/search.json", "/fixed-yet/topics.json", "/claude/pinned.json"):
        status, _, _, text = get(SITE + path)
        try:
            size = len(json.loads(text)) if status == 200 else 0
        except ValueError:
            size = 0
        want(size, path, f"{status}, {size} entries")
    status, _, _, _ = get(f"{SITE}/there-is-no-such-page/")
    want(status == 404, "a wrong address gives the 404 page", status)


def signup():
    _, _, _, text = get(f"https://raw.githubusercontent.com/{os.environ['GITHUB_REPOSITORY']}/main/data/join.json")
    api = json.loads(text)["endpoint"]
    status, _, _, text = get(f"{api}/members")
    want(status == 200 and "names" in text, "sign-up API: team list", status)

    def join(body):
        status, _, head, text = get(f"{api}/join", "POST", json.dumps(body).encode(),
                                    {"Content-Type": "application/json", "Origin": SITE}, tries=1)
        return status, head, text
    status, head, text = join({"email": "service-check@example.com", "website": "robot"})   # bot field: answers, stores nothing
    want(status == 200 and '"ok": true' in text, "sign-up API: form answers", status)
    want(head.get("access-control-allow-origin") == SITE, "sign-up API: our site may call it")
    status, _, _ = join({"email": "not-an-email"})
    want(status == 400, "sign-up API: refuses a broken email", status)
    status, _, _ = join({"email": "service-check@example.com", "topic": "no-such-bug"})
    want(status == 400, "fix alerts: refuses a bug nobody tracks", status)
    for path, lands in (("/confirm?t=made-up", "link=expired"), ("/leave?t=made-up", "leave=")):
        status, _, head, _ = get(api + path, follow=False)
        want(status == 303 and lands in head.get("location", ""), f"sign-up API: {path.split('?')[0]} link", f"{status} {head.get('location', '')}")
    for path in ("/join/", "/fixed-yet/"):
        status, _, _, text = get(SITE + path)
        want(status == 200 and api in text, f"{path} points at the live API", status)


def partners():
    status, _, _, text = get("https://gc.zgo.at/count.js")
    want(status == 200 and len(text) > 1000, "GoatCounter script", status)
    status, _, _, _ = get("https://abhimanyu9988.goatcounter.com/")
    want(status in (200, 303, 401, 403), "GoatCounter dashboard answers", status)
    status, final, _, _ = get("https://abhimanyu9988.github.io/")
    want(status == 200, "old site abhimanyu9988.github.io", f"{status} {final}")
    status, _, _, text = get("https://public.api.bsky.app/xrpc/app.bsky.actor.getProfile?actor=showmerit.bsky.social")
    want(status == 200, "Bluesky profile", f"{json.loads(text).get('followersCount')} followers, {json.loads(text).get('postsCount')} posts" if status == 200 else status)
    status, _, _, text = get("https://mastodon.social/api/v1/accounts/lookup?acct=showmerit")
    want(status == 200, "Mastodon profile", f"{json.loads(text).get('followers_count')} followers, {json.loads(text).get('statuses_count')} posts" if status == 200 else status)
    status, _, _, text = get("https://www.youtube.com/feeds/videos.xml?channel_id=UCu1z1Cm4dTZP9reSdwWHb5Q")
    newest = re.findall(r"<published>([^<]+)</published>", text)[1:2]
    want(status == 200 and newest, "YouTube channel feed", f"{status}, newest video {newest[0][:10] if newest else 'none'}", "WARN")
    for name, url in (("TikTok profile", "https://www.tiktok.com/@showmeritlabs"), ("Medium profile", "https://medium.com/@abhimanyubajaj98")):
        status, _, _, _ = get(url, tries=1)
        say("OK" if status == 200 else "WARN", name, status if status == 200 else f"{status}, often refused to robots; look at it in Chrome")


for title, check in (("Certificate and redirects", certificate), ("Domain", domain), ("DNS", dns), ("GitHub Pages", pages_setting),
                     ("Pages and links", site), ("Files other programs read", files), ("Sign-up and fix alerts", signup),
                     ("Partners and profiles", partners)):
    guard(title, check)
print(f"\nRESULT: {counts['OK']} OK, {counts['WARN']} WARN, {counts['FAIL']} FAIL")
