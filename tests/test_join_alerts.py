"""Run: python tests/test_join_alerts.py"""
import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent / "tools"))
import join_alerts  # noqa: E402

RUN = "https://github.com/Abhimanyu9988/Abhimanyu9988.github.io/actions/runs/1"
articles = [{"slug": "a", "title": "Lab A", "url": "/abhimanyu/articles/a/"}, {"slug": "b", "title": "Lab B", "url": "/abhimanyu/articles/b/"}]
rechecks = {
    "a": {"free": {"date": "2026-11-25", "run": RUN, "results": [
        {"set": "article", "versions": {"agent": "2.31.0"}, "passed": True},
        {"set": "newest", "versions": {"agent": "2.34.0"}, "passed": False}]}},
    "b": {"free": {"date": "2026-11-25", "run": RUN, "results": [{"set": "newest", "versions": {"x": "1"}, "passed": True}]}},
}
findings = [{"article": "a", "date": "2026-11-25", "what": "The agent didn't start.", "workaround": "Set X=true."}]
found = join_alerts.alerts(articles, rechecks, findings)
assert [f["id"] for f in found] == ["recheck:a:2026-11-25"], found
text = found[0]["text"]
assert "- agent 2.34.0" in text and "2.31.0" not in text and "Workaround: Set X=true." in text and RUN in text
assert "https://showmerit.com/abhimanyu/articles/a/" in text
assert join_alerts.alerts(articles, {}, []) == []
print("join alerts: all tests passed")
