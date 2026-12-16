"""Run: python tests/test_lab_ready.py. The three things of 16 Dec 2026 that must not reach the live site again."""
import pathlib
import sys
import tempfile

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent / "tools"))
import lab_ready

with tempfile.TemporaryDirectory() as d:
    root = pathlib.Path(d)
    (root / "labs/a/steps").mkdir(parents=True)
    (root / "labs/a/evidence").mkdir()
    (root / "content/me/articles").mkdir(parents=True)
    check, article = root / "labs/a/check.sh", root / "content/me/articles/a.md"
    link = "https://github.com/Abhimanyu9988/showmerit/blob/main/labs/a/"
    check.write_text('[ -n "$GH_TOKEN" ] || { echo "cannot run here: set GH_TOKEN"; exit 1; }\n[ "$KEYS" ] || { echo "CHECK FAILED: no $KEY"; exit 1; }\n')
    (root / "labs/a/steps/01.yaml").write_text("x")
    (root / "labs/a/evidence/shot.png").write_bytes(b"\xff\xfe")
    article.write_text(f"[check]({link}check.sh) and [proof]({link}evidence/shot.png).\n")
    assert lab_ready.problems(root) == []
    check.write_text('[ -n "$GH_TOKEN" ] || { echo "Set GH_TOKEN first"; exit 1; }\n')
    assert "cannot run here" in lab_ready.problems(root)[0]
    check.write_text('if [ -z "$X" ]; then\n  echo "Set CLAUDE_LAB_API_KEY"; exit 1\nfi\n')
    assert "cannot run here" in lab_ready.problems(root)[0]
    check.write_text("docker logs app 2>&1 | grep -q started || exit 1\n")
    assert "can miss a line" in lab_ready.problems(root)[0]
    check.write_text("grep -q started <(docker logs app 2>&1) || exit 1\ndocker logs app | tail -3\n")
    assert lab_ready.problems(root) == []
    check.write_text("echo ok\n")
    article.write_text(f"[proof]({link}evidence/sources.log)")
    assert lab_ready.problems(root) == ["a.md: links labs/a/evidence/sources.log, which isn't in this repo"]
    article.write_text("no links")
    (root / "labs/a/input.bin").write_bytes(b"\xff\xfe")
    assert "text files only" in lab_ready.problems(root)[0]
print("lab ready tests pass")
