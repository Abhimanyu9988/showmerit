"""Copy the ShowMerit check results for the copied labs into data/verified.json, for build.py's /abhimanyu/verified/.

The verified-labs workflow (checker/showmerit_check.py) saves showmerit.json on this repo's showmerit-results branch.
Only fields that fit their expected form are kept, and each run link must be a run of this repo, so the page never
shows text or links from anywhere else. If the fetch fails, the saved file stays as it was.
"""
import json
import os
import pathlib
import re
import urllib.request

ROOT = pathlib.Path(__file__).resolve().parent.parent
SOURCE = "https://api.github.com/repos/Abhimanyu9988/showmerit/contents/showmerit.json?ref=showmerit-results"
RUN = re.compile(r"https://github\.com/Abhimanyu9988/showmerit/actions/runs/\d+")
SINCE = "2026-12-15"     # older results could say Broke or Works for a check that never really ran, so they aren't shown
NO_SECOND_TRY = {"https://github.com/Abhimanyu9988/showmerit/actions/runs/49571804792"}   # 15 Dec: a failed check's second try
# could not start (the first try's Docker network was still there), so a failure in this run isn't "failed twice in a row"
DATE = re.compile(r"\d{4}-\d{2}-\d{2}")
LAB = re.compile(r"[a-z0-9][a-z0-9._-]{0,100}")
WORD = re.compile(r"[A-Za-z0-9][\w .+-]{0,59}")
SHA = re.compile(r"[0-9a-f]{7,40}")


def versions(found):
    if not isinstance(found, dict) or len(found) > 12:
        return None
    out = {k: v for k, v in found.items() if isinstance(k, str) and isinstance(v, str) and WORD.fullmatch(k) and WORD.fullmatch(v)}
    return out if len(out) == len(found) else None


def result(found):
    """A pinned or newest result, or None if it doesn't fit."""
    if not isinstance(found, dict):
        return None
    if found.get("same_as_pinned") is True:
        return {"same_as_pinned": True}
    vs = versions(found.get("versions"))
    passed = found.get("passed")
    if vs is None or passed not in (True, False, None):
        return None
    step = found.get("step") if isinstance(found.get("step"), str) else ""
    step = re.sub(r"[^\w .,:()/+-]", "", step)[:120]
    return {"versions": vs, "passed": passed, "step": step}


def clean(data):
    """The results with anything unexpected left out. A lab that doesn't fit is dropped whole."""
    out = {}
    for lab, rec in ((data or {}).get("labs") or {}).items():
        if not LAB.fullmatch(str(lab)) or not isinstance(rec, dict):
            continue
        if not (isinstance(rec.get("date"), str) and DATE.fullmatch(rec["date"]) and isinstance(rec.get("run"), str)
                and RUN.fullmatch(rec["run"]) and isinstance(rec.get("has_check"), bool)):
            continue
        if rec["date"] < SINCE:
            continue
        title = rec.get("title") if isinstance(rec.get("title"), str) else lab
        kept = {"title": re.sub(r"[<>\"]", "", title)[:160], "date": rec["date"], "run": rec["run"],
                "has_check": rec["has_check"], "trigger": "weekly" if rec.get("trigger") == "weekly" else "commit",
                "commit": rec["commit"] if isinstance(rec.get("commit"), str) and SHA.fullmatch(rec["commit"]) else ""}
        if rec["has_check"]:
            pinned, newest = result(rec.get("pinned")), result(rec.get("newest"))
            if pinned is None or pinned.get("same_as_pinned") or newest is None:
                continue
            if rec["run"] in NO_SECOND_TRY:
                for found in (pinned, newest):
                    if found.get("passed") is False:
                        found.update(passed=None, step="the second try couldn't start")
            kept["pinned"], kept["newest"] = pinned, newest
        out[str(lab)] = kept
    return {"labs": out}


def refresh():
    headers = {"User-Agent": "showmerit", "Accept": "application/vnd.github.raw+json"}
    if os.environ.get("GITHUB_TOKEN"):
        headers["Authorization"] = f"Bearer {os.environ['GITHUB_TOKEN']}"
    with urllib.request.urlopen(urllib.request.Request(SOURCE, headers=headers), timeout=30) as response:
        found = clean(json.load(response))
    (ROOT / "data/verified.json").write_text(json.dumps(found, indent=1, sort_keys=True) + "\n")
    print(f"Verified labs: {len(found['labs'])}")
