"""Email the team when a recheck finds that a lab behind a live article stopped working.

Reads data/rechecks.json (refresh it first with tools/rechecks.py) and any hand-written finding for the same article.
Each failed recheck run becomes one alert with its own id, and the join function never sends the same id twice, so
running this every day is safe. With --dry-run it prints the alerts and sends nothing.

Usage: python tools/join_alerts.py <function-name> <endpoint> [--dry-run]
"""
import json
import pathlib
import subprocess
import sys
import tempfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT))
import build  # noqa: E402


def versions(found):
    return ", ".join(f"{k} {v}" for k, v in found.items())


def alerts(articles, rechecks, findings):
    out = []
    for a in articles:
        record = rechecks.get(a["slug"]) or {}
        failed = []
        free = record.get("free")
        if free:
            failed += [(free, r["versions"]) for r in free["results"] if not r["passed"]]
        aws = record.get("aws")
        if aws and not aws["passed"]:
            failed.append((aws, aws["versions"]))
        if not failed:
            continue
        run = failed[0][0]
        lines = [f"Our recheck on {run['date']} reran the lab behind \"{a['title']}\" and it no longer passes with:", ""]
        lines += [f"- {versions(v)}" for _, v in failed]
        finding = next((f for f in findings if f["article"] == a["slug"] and f["date"] >= run["date"]), None)
        if finding:
            lines += ["", f"What broke: {finding['what']}"]
            if finding.get("workaround"):
                lines.append(f"Workaround: {finding['workaround']}")
        lines += ["", f"The article: {build.SITE}{a['url']}", f"Every recheck: {build.SITE}/abhimanyu/rechecks/",
                  f"The recheck run (proof): {run['run']}"]
        out.append({"id": f"recheck:{a['slug']}:{run['date']}", "subject": f"Heads up: a lab we tested broke ({a['title']})"[:150],
                    "text": "\n".join(lines)})
    return out


def main():
    function, endpoint = sys.argv[1], sys.argv[2]
    profile = json.loads((ROOT / "data/profile.json").read_text())
    found = alerts(build.load_articles(profile), build.load_rechecks(), build.load_findings())
    for alert in found:
        if "--dry-run" in sys.argv:
            print(json.dumps(alert, indent=1))
            continue
        with tempfile.TemporaryDirectory() as tmp:
            event, out = pathlib.Path(tmp, "event.json"), pathlib.Path(tmp, "out.json")
            event.write_text(json.dumps({"action": "send", "base": endpoint, **alert}))
            subprocess.run(["aws", "lambda", "invoke", "--function-name", function, "--cli-binary-format",
                            "raw-in-base64-out", "--payload", f"fileb://{event}", str(out)], check=True, stdout=subprocess.DEVNULL)
            result = json.loads(out.read_text())
        if not result.get("ok"):
            sys.exit(f"{alert['id']}: {result.get('error', 'failed')}")
        print(f"{alert['id']}: sent to {result.get('sent', 0)} members{' (already sent)' if result.get('note') else ''}")
    if not found:
        print("No broken labs, no alerts.")


if __name__ == "__main__":
    main()
