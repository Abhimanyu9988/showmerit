"""Is it fixed yet? Reads the official source behind each bug in data/fix-alerts.json and says which fixes are out.

check() fills in "fixed" for a bug whose fix is out; nothing is saved back to the repo. The site build uses it for
/fixed-yet/ (through tools/refresh.py) and the join workflow uses it to email the people who are waiting. The emails go out
once each: the join function takes the topic off a person right after their email, so running this often is safe.
If a source can't be read, or says something unexpected, the bug counts as not fixed. Nobody gets a wrong "it's fixed".

Usage: python tools/fix_alerts.py --write                                  fill in data/fix-alerts.json for this build only
       python tools/fix_alerts.py <function-name> <endpoint> [--dry-run]   email the people waiting for fixes that are out
"""
import datetime
import json
import pathlib
import re
import subprocess
import sys
import tempfile
import urllib.request

ROOT = pathlib.Path(__file__).resolve().parent.parent
DATA = ROOT / "data/fix-alerts.json"
SITE = "https://showmerit.com"

NONE = {"DNE", "not-affected"}          # that release doesn't have the package, or was never affected


def fetch(url):
    request = urllib.request.Request(url, headers={"User-Agent": "showmerit-fix-alerts"})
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


def check(alerts, read=fetch, today=None):
    for a in alerts:
        if a.get("fixed") or not a.get("watch"):
            continue
        try:
            found = ubuntu(a["watch"], read)
        except Exception as error:
            print(f"::warning title=Fix alerts::{a['id']}: couldn't read the source ({type(error).__name__}), so it counts as not fixed yet.")
            continue
        if found:
            lines = [f"- Ubuntu {number}: " + ", ".join(f"{p} {v}" for p, v in fixed.items()) for number, fixed in found.items()]
            a["fixed"] = {"date": (today or datetime.date.today()).isoformat(), "url": a["url"],
                          "text": "Ubuntu now lists fixed kernels:\n\n" + "\n".join(lines)}
    return alerts


def message(a):
    text = [f"You asked us to tell you when this is fixed: {a['title']}.", "", a["fixed"]["text"], ""]
    if a.get("do"):
        text += [f"What to do: {a['do']}", ""]
    text += [f"Check it at the source: {a['fixed'].get('url') or a['url']}", f"What we tested: {SITE}{a['article']}" if a.get("article") else "",
             "", "That was the only email you signed up for with this. If you didn't join the team as well, your address is now deleted."]
    return {"subject": f"It's fixed: {a['name']}"[:150], "text": re.sub(r"\n{3,}", "\n\n", "\n".join(text))}


def main():
    data = json.loads(DATA.read_text())
    check(data["alerts"])
    if "--write" in sys.argv:
        DATA.write_text(json.dumps(data, indent=1, ensure_ascii=False) + "\n")
        return
    function, endpoint = sys.argv[1], sys.argv[2]
    bad = []
    for a in data["alerts"]:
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
