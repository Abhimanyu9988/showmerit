"""Stop a lab from going live if the twice-a-month recheck couldn't run it, or if an article links lab proof that isn't there.

On 16 Dec 2026 eleven rechecks "failed" and almost none were real: some labs needed a key the runner doesn't have, and an
article linked an evidence file that didn't exist. Run by the site build, so a pull request with one of these fails.
"""
import pathlib
import re
import sys
import urllib.parse

ROOT = pathlib.Path(__file__).resolve().parent.parent
OURS = re.compile(r"https://github\.com/Abhimanyu9988/showmerit/(?:blob|tree)/main/([^)\s>\"'#?]+)")
NEEDS_KEY = re.compile(r"\$\{?\w*(?:KEY|TOKEN)\b|\bset \w*(?:KEY|TOKEN)\b", re.I)

# With pipefail, grep -q stops reading at the first match and the still-writing `logs` counts as a failure, so a long log
# reads as "not there". 16 Dec 2026: a Java app that had started was called "didn't start", twice.
LOGS_PIPE = re.compile(r"\blogs\b[^|#]*\|\s*grep -\w*q")


def problems(root=ROOT):
    root, found = pathlib.Path(root), []
    for check in sorted([*root.glob("labs/*/check.sh"), *root.glob("verified-labs/*/check.sh")]):
        name = check.parent.relative_to(root).as_posix()
        for line in check.read_text().splitlines():
            if "exit 1" in line and NEEDS_KEY.search(line.split("CHECK FAILED")[0]) and "echo" in line and "CHECK FAILED" not in line \
                    and "cannot run here: " not in line:
                found.append(f'{name}/check.sh: a missing key must print "cannot run here: <what it needs>" before exit 1')
        for script in sorted(check.parent.glob("*.sh")):
            if LOGS_PIPE.search(script.read_text()):
                found.append(f"{name}/{script.name}: read logs with grep -q 'x' <(docker logs y 2>&1), because logs | grep -q can miss a line")
        for path in sorted(check.parent.rglob("*")):
            rel = path.relative_to(check.parent)
            if rel.parts[0] == "evidence" or path.name in (".gitignore", ".gitattributes", ".gitkeep") or path.is_dir():
                continue
            try:
                if path.is_symlink():
                    raise ValueError
                path.read_text()
            except ValueError:                          # UnicodeDecodeError is a ValueError
                found.append(f"{name}/{rel}: the recheck copies text files only, so the lab can't use this one")
    for article in sorted(root.glob("content/*/articles/*.md")):
        for path in sorted(set(OURS.findall(article.read_text()))):
            path = urllib.parse.unquote(path.rstrip(".,;:`"))
            if not (root / path).exists():
                found.append(f"{article.name}: links {path}, which isn't in this repo")
    return found


if __name__ == "__main__":
    bad = problems()
    print("\n".join(bad) or "Labs are ready for the recheck")
    sys.exit(1 if bad else 0)
