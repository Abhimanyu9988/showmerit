"""Run: python tests/test_fix_alerts.py"""
import datetime
import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent / "tools"))
import fix_alerts as f  # noqa: E402

WATCH = {"ubuntu": "CVE-2026-10001", "packages": ["linux", "linux-aws"], "releases": {"jammy": "22.04", "noble": "24.04"}}


def source(**changed):
    rows = {("linux", "jammy"): ("released", "5.15.0-200.1"), ("linux", "noble"): ("released", "6.8.0-100.1"),
            ("linux-aws", "jammy"): ("released", "5.15.0-1100.1"), ("linux-aws", "noble"): ("released", "6.8.0-1050.1")}
    rows.update({tuple(k.split("__")): v for k, v in changed.items()})
    names = sorted({p for p, _ in rows})
    return lambda url: {"packages": [{"name": n.replace("_", "-"), "statuses": [{"release_codename": r, "status": s, "description": d}
                                      for (p, r), (s, d) in rows.items() if p == n]} for n in names]}


f.print = lambda *_, **__: None          # the checks below trigger its warnings on purpose, so keep them out of the build's log


def alert():
    return {"id": "x", "name": "X on Ubuntu", "title": "X", "url": "https://ubuntu.com/security/CVE-2026-10001", "watch": WATCH, "do": "Reboot."}


done = f.check([alert()], source(), datetime.date(2026, 12, 30))[0]
assert done["fixed"]["date"] == "2026-12-30" and "- Ubuntu 24.04: linux 6.8.0-100.1, linux-aws 6.8.0-1050.1" in done["fixed"]["text"]
mail = f.message(done)
assert mail["subject"] == "It's fixed: X on Ubuntu" and "What to do: Reboot." in mail["text"] and "\n\n\n" not in mail["text"]
for wrong in (("needed", ""), ("pending", "6.8.0-100.1"), ("released", ""), ("DNE", ""), ("something-new", "1.2")):
    assert "fixed" not in f.check([alert()], source(linux__noble=wrong))[0], wrong     # the main kernel isn't out: say nothing
assert "fixed" not in f.check([alert()], lambda url: {"oops": 1})[0]                   # an unreadable source is never a fix


def down(url):
    raise OSError("no network")


assert "fixed" not in f.check([alert()], down)[0]
by_hand = {**alert(), "fixed": {"date": "2026-12-20", "text": "Done", "url": "https://example.com"}}
assert f.check([by_hand], down)[0]["fixed"]["text"] == "Done"

# ---- a GitHub bug: closed as completed, and a release that contains every fix
API = f.API


def hub(state="CLOSED", reason="COMPLETED", prs=(("2026-12-10T10:00:00Z", "a" * 40, "o/r", True),), tags=(("v1.3.0", "2026-12-12T10:00:00Z", False, "ahead"),)):
    def read(url, body=None):
        if url == f"{API}/graphql":
            assert body["variables"] == {"owner": "o", "name": "r", "number": 7}
            nodes = [{"merged": ok, "mergedAt": at, "url": "https://github.com/o/r/pull/8", "mergeCommit": {"oid": sha}, "repository": {"nameWithOwner": repo}}
                     for at, sha, repo, ok in prs]
            return {"data": {"repository": {"issue": {"state": state, "stateReason": reason, "closedByPullRequestsReferences": {"nodes": nodes}}}}}
        if "/releases?" in url:
            return [{"tag_name": t, "published_at": at, "prerelease": pre, "draft": False, "html_url": f"https://github.com/o/r/releases/tag/{t}"} for t, at, pre, _ in tags]
        sha, tag = url.rsplit("/", 1)[1].split("...")
        status = next(s for t, _, _, s in tags if t == tag)
        return {"status": status.get(sha[0], "diverged") if isinstance(status, dict) else status}
    return read


def bug(**watch):
    return {"id": "r-7", "name": "X breaks", "title": "X breaks", "product": "Thing", "url": "https://github.com/o/r/issues/7",
            "articles": [{"url": "/a/articles/x/"}], "watch": {"github": "o/r", "issue": 7, **watch}}


def out(read, **watch):
    return f.check([bug(**watch)], read)[0].get("fixed")


got = f.check([bug()], hub())[0]
mail = f.message(got)
assert got["fixed"]["url"].endswith("/v1.3.0") and "Thing v1.3.0 is out" in mail["text"] and "Update to v1.3.0 or later." in mail["text"]
assert "https://showmerit.com/a/articles/x/" in mail["text"]
assert not out(hub(state="OPEN", reason=None))
assert not out(hub(reason="NOT_PLANNED"))
assert not out(hub(prs=()))                                                            # closed, but nothing says what fixed it
assert not out(hub(prs=(("2026-12-10T10:00:00Z", "a" * 40, "o/r", False),)))            # a pull request that was never merged
assert not out(hub(prs=(("2026-12-10T10:00:00Z", "a" * 40, "o/other", True),)))         # fixed somewhere else: a person has to look
assert not out(hub(tags=()))                                                           # merged, not released
assert not out(hub(tags=(("v1.3.0", "2026-12-09T10:00:00Z", False, "ahead"),)))         # released before the fix
assert not out(hub(tags=(("v1.2.9", "2026-12-12T10:00:00Z", False, "diverged"),)))      # a release from another branch, without it
assert not out(hub(tags=(("v1.3.0-rc.1", "2026-12-12T10:00:00Z", True, "ahead"),)))
assert not out(hub(tags=(("v0.67b0", "2026-12-12T10:00:00Z", True, "ahead"),)))
assert out(hub(tags=(("v0.67b0", "2026-12-12T10:00:00Z", True, "ahead"),)), tags=r"v0\.\d+b\d+")["url"].endswith("v0.67b0")
two = (("2026-12-10T10:00:00Z", "a" * 40, "o/r", True), ("2026-12-14T10:00:00Z", "b" * 40, "o/r", True))
assert not out(hub(prs=two, tags=(("v1.3.0", "2026-12-15T10:00:00Z", False, {"a": "ahead"}),)))   # only half of the fix
assert out(hub(prs=two, tags=(("v1.4.0", "2026-12-18T10:00:00Z", False, "ahead"), ("v1.3.0", "2026-12-15T10:00:00Z", False, {"a": "ahead"}))))["url"].endswith("v1.4.0")
assert not out(down)
assert {"dirty-wrap-ubuntu", "aws-emulator-23"} <= {a["id"] for a in f.load()}
print("fix alerts: all tests passed")
