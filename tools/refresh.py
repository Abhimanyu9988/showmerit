"""Refresh public data. If a source fails, its saved data stays as it was and the other source still runs."""
import json
import os
import pathlib
import re
import urllib.parse
import urllib.request

ROOT = pathlib.Path(__file__).resolve().parent.parent
profile = json.loads((ROOT / "data/profile.json").read_text())


def fetch(url, headers=None):
    request = urllib.request.Request(url, headers={"User-Agent": "showmerit", **(headers or {})})
    with urllib.request.urlopen(request, timeout=30) as response:
        return json.load(response)


def github():
    user = profile["github"]
    query = urllib.parse.quote(f"author:{user} is:pr is:merged -user:{user}")
    found = fetch(f"https://api.github.com/search/issues?q={query}&per_page=100&sort=updated",
                  {"Accept": "application/vnd.github+json", "Authorization": f"Bearer {os.environ['GITHUB_TOKEN']}"})
    if found.get("incomplete_results") or not found.get("items"):
        raise ValueError("incomplete result")
    rows = [{"date": item["closed_at"][:10], "repo": item["repository_url"].split("/repos/")[1],
             "number": item["number"], "title": item["title"], "url": item["html_url"]} for item in found["items"]]
    rows.sort(key=lambda row: (row["date"], row["number"]), reverse=True)
    (ROOT / "data/contributions.json").write_text(json.dumps(rows, indent=1, ensure_ascii=False) + "\n")
    print(f"GitHub: {len(rows)} merged pull requests")


def credly():
    badges, page = [], 1
    while True:
        found = fetch(f"https://www.credly.com/users/{profile['credly']}/badges.json?page={page}", {"Accept": "application/json"})
        badges += found["data"]
        if page >= found["metadata"]["total_pages"]:
            break
        page += 1
    rows = []
    for badge in badges:
        if badge.get("state") != "accepted" or badge.get("public") is False:
            continue
        template = badge["badge_template"]
        entities = template.get("issuer", {}).get("entities") or badge.get("issuer", {}).get("entities") or [{}]
        rows.append({"name": template["name"], "issuer": entities[0].get("entity", {}).get("name", ""),
                     "issued": badge.get("issued_at_date"), "expires": badge.get("expires_at_date"),
                     "url": f"https://www.credly.com/badges/{badge['id']}"})
    if not rows:
        raise ValueError("no badges")
    rows.sort(key=lambda row: (row["issued"] or "", row["name"]), reverse=True)
    (ROOT / "data/credly.json").write_text(json.dumps(rows, indent=1, ensure_ascii=False) + "\n")
    print(f"Credly: {len(rows)} badges")
    for row in rows:
        print(f"  {row['issued']} {row['expires']} {row['name']}")


def upstream():
    """Whether each issue or pull request a recheck finding links is done upstream: merged, or closed as completed.
    build.py marks a finding "Fixed upstream" from this, so the badge never waits for someone to edit it by hand."""
    findings = json.loads((ROOT / "data/recheck-findings.json").read_text()).get("findings") or []
    urls = {i["url"] for f in findings for i in f.get("issues") or [] if isinstance(i, dict) and isinstance(i.get("url"), str)}
    headers = {"Accept": "application/vnd.github+json", "Authorization": f"Bearer {os.environ['GITHUB_TOKEN']}"}
    state = {}
    for url in sorted(urls):
        found = re.fullmatch(r"https://github\.com/([\w.-]+/[\w.-]+)/(?:issues|pull)/(\d+)", url)
        if not found:
            continue
        item = fetch(f"https://api.github.com/repos/{found[1]}/issues/{found[2]}", headers)
        merged = bool((item.get("pull_request") or {}).get("merged_at"))
        state[url] = {"done": merged or (item.get("state") == "closed" and item.get("state_reason") == "completed")}
    (ROOT / "data/upstream.json").write_text(json.dumps(state, indent=1, sort_keys=True) + "\n")
    print(f"Upstream: {sum(s['done'] for s in state.values())} of {len(state)} linked items done")


def claude_pinned():
    try:
        _claude_pinned()
    except (TypeError, AttributeError) as error:      # odd data from a source: keep the build going
        raise ValueError(f"unexpected data: {error}") from error


def _claude_pinned():
    """The pinned card on /claude/ (the site owner's), built here once a day so visitors spend no GitHub lookups on it.
    Same shape as the card the page builds in the browser: commits Claude co-wrote, the self-reported gist, merged PRs."""
    import datetime
    import urllib.error
    user = profile["github"]
    auth = {"Accept": "application/vnd.github+json", "Authorization": f"Bearer {os.environ['GITHUB_TOKEN']}"}

    def fetch_gh(url, _headers=None):
        # The Actions token is refused by some public endpoints (403); those answer without a token.
        try:
            return fetch(url, auth)
        except urllib.error.HTTPError as error:
            if error.code != 403:
                raise
            print(f"  403 with the Actions token, retrying without it: {url.split('?')[0]}")
            return fetch(url, {"Accept": "application/vnd.github+json"})
    headers = None
    today = datetime.date.today()
    since = (today - datetime.timedelta(days=364)).isoformat()
    person = fetch_gh(f"https://api.github.com/users/{user}", headers)
    login = person["login"]
    q = urllib.parse.quote(f'author:{login} "Co-Authored-By: Claude" author-date:>={since}')
    commits, total = [], 0
    for page in range(1, 6):
        found = fetch_gh(f"https://api.github.com/search/commits?q={q}&sort=author-date&order=desc&per_page=100&page={page}", headers)
        total = int(found.get("total_count") or 0)
        for item in found.get("items") or []:
            date = str(item["commit"]["author"]["date"])[:10]
            url = item.get("html_url") or ""
            if re.fullmatch(r"\d{4}-\d{2}-\d{2}", date) and url.startswith("https://github.com/"):
                commits.append({"date": date, "repo": item["repository"]["full_name"], "url": url,
                                "title": (item["commit"]["message"] or "").split("\n")[0][:120]})
        if len(commits) >= total or not found.get("items"):
            break
    if not commits:
        raise ValueError("no Claude commits found")
    laptop = None
    gid = profile.get("claude_gist")              # known gist: read its raw file, which needs no API call at all
    if gid:
        card = fetch(f"https://gist.githubusercontent.com/{login}/{gid}/raw/showmerit-claude.json")
        laptop = {"id": gid, "url": f"https://gist.github.com/{login}/{gid}", "days": card.get("days") or []}
    for gist in ([] if laptop else fetch_gh(f"https://api.github.com/users/{login}/gists?per_page=100", headers)):
        if "showmerit-claude.json" in (gist.get("files") or {}):
            full = fetch_gh(f"https://api.github.com/gists/{gist['id']}", headers)
            days = json.loads(full["files"]["showmerit-claude.json"]["content"] or "{}").get("days") or []
            laptop = {"id": full["id"], "url": full["html_url"], "days": days}
            break
    merged = {}
    for days in (91, 365):
        start = (today - datetime.timedelta(days=days - 1)).isoformat()
        mq = f"author:{login} is:pr is:merged merged:>={start} -user:{login}"
        found = fetch_gh(f"https://api.github.com/search/issues?q={urllib.parse.quote(mq)}&per_page=1", headers)
        merged[str(days)] = {"count": int(found["total_count"]),
                             "url": "https://github.com/search?type=pullrequests&q=" + urllib.parse.quote(mq)}
    data = {"login": login, "avatar": person.get("avatar_url"), "built": today.isoformat(),
            "gh": {"commits": commits, "capped": total > len(commits)}, "laptop": laptop, "merged": merged}
    (ROOT / "data/claude-pinned.json").write_text(json.dumps(data, indent=1, ensure_ascii=False) + "\n")
    print(f"Claude card: {len(commits)} commits, {len(laptop['days']) if laptop else 0} self-reported days")


def rechecks():
    import rechecks as found          # the lab recheck results, from the pipeline repo's public analytics branch
    found.refresh()


def verified():
    import verified as found          # the copied labs' check results, from this repo's showmerit-results branch
    found.refresh()


for source in (github, credly, claude_pinned, rechecks, upstream, verified):
    try:
        source()
    except (OSError, ValueError, KeyError) as error:
        print(f"Kept saved {source.__name__} data: {error}")
