"""Is it fixed yet? Finds the bugs readers can wait for, asks the official source about each, and says which fixes are out.

A bug comes from an article's front matter, and the article then shows a "tell me when it's fixed" box next to its text:

    fix_alert:
      bug: https://github.com/aws/aws-emulator/issues/23      the project's own issue
      name: AWS Emulator's certificate doesn't cover service names
      product: AWS Emulator
      tags: 'v0\\.\\d+b\\d+'      only if its releases aren't numbered like 1.2.3 or v1.2.3

or from data/fix-alerts.json, for what isn't a GitHub issue (Ubuntu's kernels) and for a fix entered by hand.
A GitHub bug counts as fixed only when the project closed it as completed AND a published release contains every merged
pull request that closed it. A merged fix that isn't released yet is not a fix for a reader.
If a source can't be read, or says something unexpected, the bug counts as not fixed. Nobody gets a wrong "it's fixed".

The site build writes what it found to data/fix-status.json (not saved in the repo). The join workflow emails the people who
are waiting, once each: the join function takes the topic off a person right after their email, so running often is safe.

Usage: python tools/fix_alerts.py --write                                  look everything up for this build
       python tools/fix_alerts.py <function-name> <endpoint> [--dry-run]   email the people waiting for fixes that are out
"""
import datetime
import json
import os
import pathlib
import re
import subprocess
import sys
import tempfile
import urllib.request

import frontmatter

ROOT = pathlib.Path(__file__).resolve().parent.parent
DATA = ROOT / "data/fix-alerts.json"
STATUS = ROOT / "data/fix-status.json"
SITE = "https://showmerit.com"
API = "https://api.github.com"

NONE = {"DNE", "not-affected"}          # that release doesn't have the package, or was never affected
ISSUE = re.compile(r"https://github\.com/([\w.-]+/[\w.-]+)/issues/(\d+)")
TAG = r"v?\d+\.\d+\.\d+"                # a normal release: no release candidates, betas or chart tags
CLOSED_BY = """query($owner: String!, $name: String!, $number: Int!) { repository(owner: $owner, name: $name) { issue(number: $number) {
  state stateReason closedByPullRequestsReferences(first: 20, includeClosedPrs: true) { nodes { merged mergedAt url mergeCommit { oid } repository { nameWithOwner } } } } } }"""


def load():
    """Every bug people can wait for, each with the articles that show its box ("articles": [{slug, url, title}])."""
    alerts = {a["id"]: {**a, "articles": []} for a in json.loads(DATA.read_text())["alerts"]}
    shown_on = {slug: a["id"] for a in json.loads(DATA.read_text())["alerts"] for slug in a.get("articles", [])}
    for path in sorted((ROOT / "content").glob("*/articles/*.md")):
        post = frontmatter.load(path)
        wanted = post.get("fix_alert") or shown_on.get(path.stem)
        if not wanted:
            continue
        if isinstance(wanted, dict):
            link = ISSUE.fullmatch(str(wanted.get("bug", "")))
            if not link or not wanted.get("name") or not wanted.get("product"):
                raise SystemExit(f"{path.name}: fix_alert needs bug (a GitHub issue link), name and product")
            key = f"{link[1].split('/')[1]}-{link[2]}".lower().replace(".", "-").replace("_", "-")
            alerts.setdefault(key, {
                "id": key, "name": wanted["name"], "title": wanted["name"], "waiting_for": f"a release of {wanted['product']} with the fix",
                "product": wanted["product"], "url": wanted["bug"], "url_label": f"{link[1].split('/')[1]} #{link[2]}", "articles": [],
                "watch": {"github": link[1], "issue": int(link[2]), **({"tags": wanted["tags"]} if wanted.get("tags") else {})},
                **{k: wanted[k] for k in ("do", "fixed") if wanted.get(k)}})
        else:
            key = wanted
        if key not in alerts:
            raise SystemExit(f"{path.name}: fix_alert {key} isn't in data/fix-alerts.json")
        alerts[key]["articles"].append({"slug": path.stem, "title": post["title"], "url": f"/{path.parts[-3]}/articles/{path.stem}/"})
    found = json.loads(STATUS.read_text()) if STATUS.exists() else {}
    for a in alerts.values():
        if not re.fullmatch(r"[a-z0-9-]{1,60}", a["id"]) or not a["url"].startswith("https://"):
            raise SystemExit(f"fix alerts: {a['id']} needs a slug and an official https:// link")
        if a["id"] in found and not a.get("fixed"):
            a["fixed"] = found[a["id"]]
    return list(alerts.values())


def fetch(url, body=None):
    headers = {"User-Agent": "showmerit-fix-alerts"}
    token = os.environ.get("GITHUB_TOKEN")
    if url.startswith(API + "/") and token:             # the token only ever goes to GitHub
        headers["Authorization"] = f"Bearer {token}"
    request = urllib.request.Request(url, data=json.dumps(body).encode() if body else None, headers=headers)
    with urllib.request.urlopen(request, timeout=40) as response:
        return json.load(response)


def ubuntu(watch, read=fetch):
    """{release number: {package: fixed version}} when every watched package is fixed in every watched release, else None."""
    cve = watch["ubuntu"]
    if not re.fullmatch(r"CVE-\d{4}-\d{4,7}", cve):
        raise ValueError(f"not a CVE: {cve}")
    packages = {p["name"]: {s["release_codename"]: s for s in p["statuses"]} for p in read(f"https://ubuntu.com/security/cves/{cve}.json")["packages"]}
    found = {}
    for code, number in watch["releases"].items():
        for name in watch["packages"]:
            status = packages[name].get(code) or {}
            if status.get("status") == "released" and re.search(r"\d", str(status.get("description") or "")):
                found.setdefault(number, {})[name] = status["description"].strip()
            elif status.get("status") not in NONE:
                return None
        if watch["packages"][0] not in found.get(number, {}):      # the main kernel must really have a fixed version
            return None
    return found


def github(watch, read=fetch):
    """The first published release that contains every merged pull request that closed the issue, else None."""
    repo, number = watch["github"], watch["issue"]
    owner, name = repo.split("/")
    answer = read(f"{API}/graphql", {"query": CLOSED_BY, "variables": {"owner": owner, "name": name, "number": number}})
    issue = answer["data"]["repository"]["issue"]
    if issue["state"] != "CLOSED":
        return None
    fixes = [p for p in issue["closedByPullRequestsReferences"]["nodes"] if p["merged"]]
    if issue["stateReason"] != "COMPLETED" or not fixes or any(p["repository"]["nameWithOwner"].lower() != repo.lower() for p in fixes):
        print(f"::warning title=Fix alerts::{repo}#{number} is closed ({issue['stateReason']}), but no merged fix in that repository says so. "
              "Test it, then enter the fix by hand or take the box off.")
        return None
    merged = max(p["mergedAt"] for p in fixes)
    releases = [r for r in read(f"{API}/repos/{repo}/releases?per_page=100") if not r["draft"] and r["published_at"] >= merged
                and re.fullmatch(watch.get("tags") or TAG, r["tag_name"]) and (watch.get("tags") or not r["prerelease"])]
    for release in sorted(releases, key=lambda r: r["published_at"]):
        if all(read(f"{API}/repos/{repo}/compare/{p['mergeCommit']['oid']}...{release['tag_name']}")["status"] in ("ahead", "identical") for p in fixes):
            return release["tag_name"], release["html_url"], fixes[0]["url"]
    return None


def look_up(a, read, day):
    """What to tell people when this bug's fix is out, or None."""
    if "ubuntu" in a["watch"]:
        found = ubuntu(a["watch"], read)
        lines = [f"- Ubuntu {number}: " + ", ".join(f"{p} {v}" for p, v in fixed.items()) for number, fixed in (found or {}).items()]
        return found and {"date": day, "url": a["url"], "text": "Ubuntu now lists fixed kernels:\n\n" + "\n".join(lines)}
    found = github(a["watch"], read)
    return found and {"date": day, "url": found[1], "do": f"Update to {found[0]} or later.",
                      "text": f"{a['product']} {found[0]} is out, and it has the fix:\n{found[2]}"}


def check(alerts, read=fetch, today=None):
    for a in alerts:
        if a.get("fixed") or not a.get("watch"):
            continue
        try:
            found = look_up(a, read, (today or datetime.date.today()).isoformat())
        except Exception as error:
            print(f"::warning title=Fix alerts::{a['id']}: couldn't read the source ({type(error).__name__}), so it counts as not fixed yet.")
            continue
        if found:
            a["fixed"] = found
    return alerts


def message(a):
    text = [f"You asked us to tell you when this is fixed: {a['title']}.", "", a["fixed"]["text"], ""]
    todo = a.get("do") or a["fixed"].get("do")
    if todo:
        text += [f"What to do: {todo}", ""]
    text += [f"Check it at the source: {a['fixed'].get('url') or a['url']}", *[f"The article you read: {SITE}{x['url']}" for x in a.get("articles", [])[:1]],
             "", "That was the only email you signed up for with this. If you didn't join the team as well, your address is now deleted."]
    return {"subject": f"It's fixed: {a['name']}"[:150], "text": re.sub(r"\n{3,}", "\n\n", "\n".join(text))}


def main():
    alerts = check(load())
    if "--write" in sys.argv:
        STATUS.write_text(json.dumps({a["id"]: a["fixed"] for a in alerts if a.get("fixed")}, indent=1, ensure_ascii=False) + "\n")
        print("\n".join(f"{a['id']}: {'fixed' if a.get('fixed') else 'not fixed yet'}, {len(a['articles'])} article(s)" for a in alerts))
        return
    function, endpoint = sys.argv[1], sys.argv[2]
    bad = []
    for a in alerts:
        if not a.get("fixed"):
            print(f"{a['id']}: not fixed yet")
            continue
        event = {"action": "fixed", "topic": a["id"], "base": endpoint, **message(a)}
        if "--dry-run" in sys.argv:
            print(json.dumps(event, indent=1))
            continue
        with tempfile.TemporaryDirectory() as tmp:
            src, out = pathlib.Path(tmp, "event.json"), pathlib.Path(tmp, "out.json")
            src.write_text(json.dumps(event))
            subprocess.run(["aws", "lambda", "invoke", "--function-name", function, "--cli-binary-format", "raw-in-base64-out",
                            "--payload", f"fileb://{src}", str(out)], check=True, stdout=subprocess.DEVNULL)
            result = json.loads(out.read_text())
        print(f"{a['id']}: sent to {result.get('sent', 0)}, {result.get('failed', 0)} not sent")
        if not result.get("ok"):
            bad.append(a["id"])
    if bad:
        sys.exit(f"Not everyone was reached for {', '.join(bad)}. The next run tries them again.")


if __name__ == "__main__":
    main()
