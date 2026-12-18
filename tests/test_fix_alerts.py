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
print("fix alerts: all tests passed")
