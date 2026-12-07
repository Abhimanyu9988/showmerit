"""Post articles to Bluesky and Mastodon with no one in the loop.

Each run posts every article due today (its LinkedIn day, or its date) that isn't on the account yet, plus older
articles from the backlog, oldest first: 2 a day on even dates, 1 on odd dates (Abhi, 7 Dec 2026). Backlog posts
already made today count against that, so several runs in one day never post more.
"Already posted" is read from the accounts themselves (a post that links the article's URL), so no state is stored.
A platform whose secrets aren't set is skipped. LinkedIn is never touched: Abhi posts there himself.

Secrets: BLUESKY_HANDLE, BLUESKY_APP_PASSWORD (an app password, not the account password),
MASTODON_TOKEN (write:statuses), MASTODON_INSTANCE (default https://mastodon.social)."""
import datetime
import json
import os
import pathlib
import sys
import urllib.error
import urllib.request

import frontmatter

ROOT = pathlib.Path(__file__).resolve().parent.parent
SITE = "https://showmerit.com"
TODAY = datetime.datetime.now(datetime.timezone(datetime.timedelta(hours=1))).date().isoformat()   # Brussels
DRY = "--dry-run" in sys.argv


def call(url, body=None, headers=None, raw=None, ctype="application/json"):
    data = raw if raw is not None else (json.dumps(body).encode() if body is not None else None)
    head = {"User-Agent": "showmerit-social", **(headers or {})}
    if data is not None:
        head["Content-Type"] = ctype
    with urllib.request.urlopen(urllib.request.Request(url, data=data, headers=head), timeout=30) as response:
        return json.load(response)


def articles():
    found = []
    for path in sorted((ROOT / "content").glob("*/articles/*.md")):
        if path.stem.startswith("open-source-summary"):
            continue
        post = frontmatter.load(path)
        due = str(post.get("linkedin_date") or post.get("date"))
        if due > TODAY:
            continue
        slug = path.parent.parent.name
        found.append({"due": due, "title": str(post["title"]).strip(), "description": " ".join(str(post.get("description", "")).split()),
                      "url": f"{SITE}/{slug}/articles/{path.stem}/", "tags": [str(t) for t in post.get("tags", [])]})
    return sorted(found, key=lambda a: a["due"])


def pick(items, posted, posted_today):
    quota = 2 if int(TODAY[-2:]) % 2 == 0 else 1
    done = sum(1 for a in items if a["url"] in posted_today and a["due"] < TODAY)
    todo = [a for a in items if a["url"] not in posted]
    today = [a for a in todo if a["due"] == TODAY]
    backlog = [a for a in todo if a["due"] < TODAY][:max(0, quota - done)]
    return today + backlog


def brussels_day(stamp):
    when = datetime.datetime.fromisoformat(stamp.replace("Z", "+00:00"))
    return when.astimezone(datetime.timezone(datetime.timedelta(hours=1))).date().isoformat()


def cut(text, limit):
    return text if len(text) <= limit else text[:limit - 1].rsplit(" ", 1)[0] + "…"


def hashtags(article):
    tags = ["#" + t.replace("-", "").replace(" ", "") for t in article["tags"][:3]]
    return " ".join(tags + ["#showmerit"])


# ---------- Bluesky ----------
def bluesky():
    handle, password = os.environ.get("BLUESKY_HANDLE"), os.environ.get("BLUESKY_APP_PASSWORD")
    if not (handle and password):
        print("Bluesky: secrets not set, skipped")
        return
    pds = "https://bsky.social/xrpc"
    session = call(f"{pds}/com.atproto.server.createSession", {"identifier": handle, "password": password})
    auth = {"Authorization": f"Bearer {session['accessJwt']}"}
    feed = call(f"{pds}/app.bsky.feed.getAuthorFeed?actor={session['did']}&limit=100", headers=auth)
    posted, posted_today = set(), set()
    for item in feed.get("feed", []):
        record = item["post"].get("record", {})
        uri = record.get("embed", {}).get("external", {}).get("uri")
        if uri:
            posted.add(uri)
            if brussels_day(record.get("createdAt", "1970-01-01T00:00:00Z")) == TODAY:
                posted_today.add(uri)
    for article in pick(articles(), posted, posted_today):
        text = cut(article["title"], 240) + "\n\n" + hashtags(article)
        external = {"uri": article["url"], "title": cut(article["title"], 300), "description": cut(article["description"], 300)}
        try:   # the article's own share picture as the card thumbnail
            with urllib.request.urlopen(urllib.request.Request(article["url"] + "share.png", headers={"User-Agent": "showmerit-social"}), timeout=30) as r:
                image = r.read()
            if len(image) < 950_000 and not DRY:
                external["thumb"] = call(f"{pds}/com.atproto.repo.uploadBlob", raw=image, headers=auth, ctype="image/png")["blob"]
        except urllib.error.URLError:
            pass
        facets = []
        for word in hashtags(article).split():
            start = text.encode().find(word.encode())
            facets.append({"index": {"byteStart": start, "byteEnd": start + len(word.encode())},
                           "features": [{"$type": "app.bsky.richtext.facet#tag", "tag": word[1:]}]})
        record = {"$type": "app.bsky.feed.post", "text": text, "facets": facets, "langs": ["en"],
                  "createdAt": datetime.datetime.now(datetime.timezone.utc).isoformat().replace("+00:00", "Z"),
                  "embed": {"$type": "app.bsky.embed.external", "external": external}}
        if DRY:
            print("Bluesky (dry run):", text, article["url"])
            continue
        call(f"{pds}/com.atproto.repo.createRecord", {"repo": session["did"], "collection": "app.bsky.feed.post", "record": record}, headers=auth)
        print("Bluesky: posted", article["url"])


# ---------- Mastodon ----------
def mastodon():
    token = os.environ.get("MASTODON_TOKEN")
    if not token:
        print("Mastodon: secrets not set, skipped")
        return
    base = os.environ.get("MASTODON_INSTANCE") or "https://mastodon.social"
    auth = {"Authorization": f"Bearer {token}"}
    # The token only has write:statuses, so read the account's public posts without it.
    me = call(f"{base}/api/v1/accounts/lookup?acct={os.environ.get('MASTODON_ACCOUNT') or 'showmerit'}")
    statuses = call(f"{base}/api/v1/accounts/{me['id']}/statuses?limit=40&exclude_replies=true")
    posted = {a["url"] for a in articles() if any(a["url"] in s.get("content", "") for s in statuses)}
    posted_today = {a["url"] for a in articles()
                    if any(a["url"] in s.get("content", "") and brussels_day(s["created_at"]) == TODAY for s in statuses)}
    for article in pick(articles(), posted, posted_today):
        tail = "\n\n" + article["url"] + "\n\n" + hashtags(article)
        text = cut(article["title"], 200) + "\n\n" + cut(article["description"], 480 - len(tail) - min(len(article["title"]), 200)) + tail
        if DRY:
            print("Mastodon (dry run):", text)
            continue
        call(f"{base}/api/v1/statuses", {"status": text, "visibility": "public", "language": "en"},
             headers={**auth, "Idempotency-Key": article["url"]})
        print("Mastodon: posted", article["url"])


if __name__ == "__main__":
    failed = False
    for platform in (bluesky, mastodon):
        try:
            platform()
        except Exception as error:   # one platform failing never stops the other
            print(f"{platform.__name__}: {error}")
            failed = True
    sys.exit(1 if failed else 0)
