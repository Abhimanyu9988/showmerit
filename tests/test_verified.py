"""Run: python tests/test_verified.py. The checker's plan and merge, the cleaning of its results, and the verified page."""
import json
import pathlib
import sys
import tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))
sys.path.insert(0, str(ROOT / "tools"))
sys.path.insert(0, str(ROOT / "checker"))
import build
import showmerit_check as checker
import verified

RUN = "https://github.com/Abhimanyu9988/showmerit/actions/runs/7"
failures = []


def check(name, ok):
    print(("PASS " if ok else "FAIL ") + name)
    if not ok:
        failures.append(name)


# ---------- checker: plan only the labs a commit changed, and merge into the saved results ----------
checker.newest = lambda found: ({"agent": {"old": "2.33.1", "new": "2.34.0"}} if found else {}, [])
with tempfile.TemporaryDirectory() as d:
    root = pathlib.Path(d) / "labs"
    for lab, pin in (("a-lab", True), ("b-lab", False)):
        (root / lab / "evidence").mkdir(parents=True)
        (root / lab / "README.md").write_text(f"# The {lab} title\n")
        (root / lab / "check.sh").write_text(
            "curl -LO https://github.com/open-telemetry/opentelemetry-java-instrumentation/releases/download/v2.33.1/opentelemetry-javaagent.jar\n"
            if pin else "echo ok\n")
        (root / lab / "evidence" / "out.json").write_text("{}")
    (root / "c-notes").mkdir()                           # not a lab: no check.sh and no README.md
    (root / "a-lab" / "steps").mkdir()
    (root / "a-lab" / "steps" / "01.yaml").write_text("kind: Deployment\n")
    (root / "a-lab" / "requests.tsv").write_text("case\n")
    (root / "a-lab" / "odd").mkdir()
    (root / "a-lab" / "odd" / "input.bin").write_text("x")
    check("checker: a check gets its steps/ and .tsv files", {"steps/01.yaml", "requests.tsv"} <= {f["path"] for f in checker.lab_files(str(root), "a-lab")})
    check("checker: files a check won't get are named", checker.left_out(str(root), "a-lab") == ["odd/input.bin"])
    planned = checker.plan(str(root))
    check("checker: a lab is a folder with a check.sh or README.md", [a["lab"] for a in planned] == ["a-lab", "b-lab"])
    check("checker: evidence is not part of a lab", all(f["path"] != "evidence/out.json" for f in checker.lab_files(str(root), "a-lab")))
    check("checker: a newer release adds a newest run", checker.matrix(planned) == [
        {"lab": "a-lab", "set": "pinned"}, {"lab": "a-lab", "set": "newest"}, {"lab": "b-lab", "set": "pinned"}])
    check("checker: a commit runs only the labs it changed",
          [a["lab"] for a in checker.plan(str(root), [f"{root}/b-lab/check.sh", "README.md"])] == ["b-lab"])
    out = pathlib.Path(d) / "new"
    checker.prepare(str(root), planned[0], "newest", out)
    check("checker: the newest set rewrites the pinned version", "/download/v2.34.0/" in (out / "check.sh").read_text())

results = [{"lab": "a-lab", "set": "pinned", "passed": True, "step": ""},
           {"lab": "a-lab", "set": "newest", "passed": False, "step": "start the app"}]
previous = {"labs": {"old-lab": {"title": "Old", "has_check": False, "date": "2026-12-15", "run": RUN, "commit": "", "trigger": "commit"}}}
merged = checker.collect(planned[:1], results, previous, RUN, "abc1234", "commit", "2026-12-16")
check("checker: labs not run this time keep their last result", "old-lab" in merged["labs"])
check("checker: this run's result is saved with versions and the failing step",
      merged["labs"]["a-lab"]["newest"] == {"versions": {"agent": "2.34.0"}, "passed": False, "step": "start the app"}
      and merged["labs"]["a-lab"]["pinned"]["passed"] is True)
check("checker: a failure keeps only the step heading, redacted",
      checker.outcome("x", "pinned", "failure", "== deploy\npassword=hunter2 error\nCHECK FAILED")["step"] == "deploy")
check("checker: a check that can't start on the runner has no verdict, not a failure",
      checker.outcome("x", "pinned", "failure", "pulling image\ncannot run here: set GH_TOKEN\n")["passed"] is None
      and checker.outcome("x", "pinned", "failure", "cannot run here: set GH_TOKEN\nCHECK FAILED")["passed"] is False)
check("checker: a refused download has no verdict, a missing file or a failed check is a failure",
      checker.outcome("x", "pinned", "failure", "[FATAL] Could not transfer artifact a:b:pom:1 from central")["passed"] is None
      and checker.outcome("x", "pinned", "failure", "Could not find artifact a:b:pom:1 in central")["passed"] is False
      and checker.outcome("x", "pinned", "failure", "429 Too Many Requests\nCHECK FAILED: no spans")["passed"] is False)
check("checker: a check stopped by the runner has no verdict, not a failure",
      checker.outcome("x", "pinned", "cancelled", "")["passed"] is None and checker.outcome("x", "pinned", "success", "")["passed"] is True)

# ---------- cleaning what the page reads ----------
good = merged["labs"]["a-lab"]
bad_run = {**good, "run": "https://evil.example/actions/runs/1"}
cleaned = verified.clean({"labs": {"a-lab": good, "b-lab": bad_run, "BAD LAB": good, "old-lab": previous["labs"]["old-lab"]}})["labs"]
check("verified: a run link from anywhere else drops the lab", "b-lab" not in cleaned and "BAD LAB" not in cleaned)
check("verified: good records are kept", set(cleaned) == {"a-lab", "old-lab"})
check("verified: results from before the checks were fixed are dropped", verified.clean({"labs": {"a-lab": {**good, "date": "2026-12-13"}}})["labs"] == {})
half = {**good, "run": next(iter(verified.NO_SECOND_TRY)), "pinned": {"versions": {}, "passed": False, "step": "x"}, "newest": {"same_as_pinned": True}}
check("verified: a failure without a second try isn't called broken", verified.clean({"labs": {"a-lab": half}})["labs"]["a-lab"]["pinned"]["passed"] is None)
check("verified: any other run's failure still is", verified.clean({"labs": {"a-lab": {**half, "run": good["run"]}}})["labs"]["a-lab"]["pinned"]["passed"] is False)
check("verified: odd text in a step is stripped",
      verified.result({"versions": {}, "passed": False, "step": "<script>x</script> boom"})["step"] == "scriptx/script boom")

# ---------- the page ----------
html = build.verified_page({"name": "Abhimanyu", "slug": "abhimanyu"}, cleaned)
check("page: the checked count matches the list", "<h2>Checked labs (1)</h2>" in html and html.count('class="stub broke"') == 1)
check("page: a newest-version break says which versions and where", "Broke with the newest (agent 2.34.0), at step: start the app" in html)
check("page: a lab with no check is listed apart", "<h2>No check yet (1)</h2>" in html)
check("page: every checked line links to its run", RUN in html)
stopped = {**good, "pinned": {"versions": {}, "passed": None, "step": "didn't finish in time"}}
check("page: a check that didn't finish says so and isn't called broken",
      "Not run" in build.verified_page({"name": "A", "slug": "abhimanyu"}, {"a-lab": stopped}) and
      'class="stub broke"' not in build.verified_page({"name": "A", "slug": "abhimanyu"}, {"a-lab": stopped}))

print(f"{len(failures)} failed" if failures else "ALL PASSED")
sys.exit(1 if failures else 0)
