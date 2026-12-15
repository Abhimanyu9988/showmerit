#!/usr/bin/env python3
"""ShowMerit check: runs every lab's check.sh in the repo that calls it, with the versions the lab pins and with the
newest releases of what it pins, and saves one public results file that ShowMerit reads.

Called by the reusable workflow .github/workflows/showmerit-check.yml. A lab is any folder under the labs folder that
holds a check.sh. Version detection and replacement are copied from the pipeline's recheck.py (same owner), so a lab
here is checked exactly as a published article's lab is.

Commands:
  plan <labs> <out.json> [changed-paths-file]   what to run; with the file, only labs whose files changed
  prepare <labs> <plan.json> <lab> <set> <dest>  write one lab, with the newest versions for set=newest
  outcome <lab> <set> <success|failure|cancelled|skipped> <log> <out.json>
  collect <plan.json> <results-dir> <previous.json|-> <out.json>   merge this run into the saved results
Must not: print or save secrets (failure text is redacted and only the failing step's heading is saved publicly),
write anywhere but the files named, or fail the run because a lab failed.
"""
import datetime, hashlib, json, os, pathlib, re, sys, urllib.error, urllib.parse, urllib.request

UA = {"User-Agent": "showmerit-recheck"}
AGENT_RX = re.compile(r"https://github\.com/([\w.-]+/[\w.-]+)/releases/download/v?(\d+\.\d+\.\d+)/([\w.-]+\.jar)")
REPO_ADD = re.compile(r"helm\s+repo\s+add\s+([\w.-]+)\s+(https://[^\s\"']+)")
VERSION_ARG = re.compile(r"--version[ =]\"?(\$\{?\w+\}?|\d+\.\d+\.\d+)\"?")
IMAGE_RX = re.compile(r"(?:\bimage:\s*|\bimage\s*=\s*|--image[= ])[\"']?((?:[a-z0-9.-]+\.[a-z]{2,}/)?[a-z0-9][a-z0-9._/-]*):(\d[\w.-]*)")
TAG_RX = re.compile(r"(\d+(?:[._]\d+)*)((?:-[a-z0-9.]+)*)")
FAILED_LINE = re.compile(r"CHECK FAILED|HERO_RESULT: not_|error|fail|refused|denied|timed out|not found|exception", re.I)
# A server that refused or dropped a download, as shared runners often see. A file that no longer exists isn't one of these.
NO_DOWNLOAD = re.compile(r"Could not transfer artifact|toomanyrequests|429 Too Many Requests", re.I)
SAFE = re.compile(r"(?:(?:k8s|steps)/)?[a-z0-9][a-z0-9_.-]{0,60}\.(?:tf|sh|ya?ml|json|tpl|md|py|txt|tsv|conf|env)", re.I)

def fetch(url, headers=None, method="GET", timeout=30):
    """(status, final url, body bytes). Tests replace this, so no test reaches the network."""
    req = urllib.request.Request(url, method=method, headers={**UA, **(headers or {})})
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return r.status, r.geturl(), r.read()

def fetch_json(url, headers=None):
    return json.loads(fetch(url, headers)[2])

def gh_headers():
    tok = os.environ.get("GH_READ_TOKEN") or os.environ.get("GITHUB_TOKEN")
    return {"Accept": "application/vnd.github+json", **({"Authorization": f"Bearer {tok}"} if tok else {})}

def pins(files):
    """What a lab pins: the Java agent it downloads, each Helm chart version and each tagged image. Each pin keeps the
    file and line it was read from, so only that version is changed."""
    found, repos = [], {}
    for f in files:
        for m in REPO_ADD.finditer(f["content"]):
            repos.setdefault(m[1], m[2])
    for f in files:
        lines = f["content"].split("\n")
        for i, line in enumerate(lines):
            for m in AGENT_RX.finditer(line):
                found.append({"kind": "agent", "key": "agent", "repo": m[1], "jar": m[3], "version": m[2],
                              "path": f["path"], "line": i})
            for m in IMAGE_RX.finditer(line):
                found.append({"kind": "image", "key": m[1].rsplit("/", 1)[-1], "image": m[1], "version": m[2],
                              "path": f["path"], "line": i})
            if not f["path"].endswith(".sh"):
                continue
            for m in VERSION_ARG.finditer(line):
                start = i
                while start and lines[start - 1].rstrip().endswith("\\"):
                    start -= 1
                end = i
                while end < len(lines) - 1 and lines[end].rstrip().endswith("\\"):
                    end += 1
                command = " ".join(lines[start:end + 1])
                ref = next((c for c in re.findall(r"\b([\w.-]+)/([\w.-]+)\b", command) if c[0] in repos), None)
                if not ref:
                    continue
                where, version = i, m[1]
                if version.startswith("$"):           # --version "$VAR", with VAR="${VAR:-1.2.3}" set in the same file
                    var = version.strip("${}")
                    d = next(((j, x) for j, x in enumerate(lines) if re.match(
                        rf"\s*(?:export\s+)?{var}=\"?(?:\$\{{\w+:-)?\d+\.\d+\.\d+", x)), None)
                    if not d:
                        continue
                    where, version = d[0], re.search(r"\d+\.\d+\.\d+", d[1])[0]
                found.append({"kind": "chart", "key": f"{ref[1]} chart", "repo_url": repos[ref[0]], "chart": ref[1],
                              "version": version, "path": f["path"], "line": where})
    seen, out = set(), []
    for p in found:
        mark = (p["path"], p["line"], p["kind"], p["key"])
        if mark not in seen:
            seen.add(mark)
            out.append(p)
    return out

def versions(found, changes=None):
    """{name: version} for display, agent first, then charts, then images."""
    order = {"agent": 0, "chart": 1, "image": 2}
    out = {}
    for p in sorted(found, key=lambda p: order[p["kind"]]):
        out.setdefault(p["key"], (changes or {}).get(p["key"], {}).get("new") or p["version"])
    return out

def semver(v):
    return tuple(int(x) for x in re.findall(r"\d+", v))

def newest_agent(pin):
    """(version, sha256 or None). The checksum lets a lab that verifies its download keep doing so."""
    rel = fetch_json(f"https://api.github.com/repos/{pin['repo']}/releases/latest", gh_headers())
    tag = str(rel.get("tag_name", "")).lstrip("v")
    if not re.fullmatch(r"\d+\.\d+\.\d+", tag):
        raise ValueError(f"{pin['repo']}: latest release {tag!r} is not a version")
    asset = next((a for a in rel.get("assets") or [] if a.get("name") == pin["jar"]), {})
    digest = str(asset.get("digest") or "")
    return tag, digest.split(":", 1)[1] if digest.startswith("sha256:") else None

def jar_sha256(pin, version):
    url = f"https://github.com/{pin['repo']}/releases/download/v{version}/{pin['jar']}"
    return hashlib.sha256(fetch(url, timeout=120)[2]).hexdigest()

def newest_chart(pin):
    """The highest stable version in the chart's Helm repository index. Read line by line: no YAML library."""
    text = fetch(pin["repo_url"].rstrip("/") + "/index.yaml", timeout=60)[2].decode("utf-8", "replace")
    got, inside = [], False
    for line in text.split("\n"):
        if re.match(r"  [\w.-]+:\s*$", line):
            inside = line.strip()[:-1] == pin["chart"]
        elif inside:
            m = re.match(r"    version:\s*[\"']?(\d+\.\d+\.\d+)[\"']?\s*$", line)
            if m:
                got.append(m[1])
    if not got:
        raise ValueError(f"no stable version of {pin['chart']} in its index")
    return max(got, key=semver)

def tag_shape(tag):
    """'17.0.13_11-jdk' -> ('N.N.N_N', '-jdk', 17). A newer tag must keep the same shape, suffix and major version:
    a new major release of a base image is a different setup from the one the article describes."""
    m = TAG_RX.fullmatch(tag)
    if not m:
        return None
    return re.sub(r"\d+", "N", m[1]), m[2], int(re.match(r"\d+", m[1])[0])

def hub_repo(image):
    """The Docker Hub repository for an image, or None for a registry this does not look up."""
    if image.startswith("public.ecr.aws/docker/library/"):    # AWS's mirror of the Docker official images
        return "library/" + image.rsplit("/", 1)[1]
    if "." in image.split("/")[0]:
        return None
    return image if "/" in image else "library/" + image

def ecr_has(image, tag):
    token = fetch_json("https://public.ecr.aws/token/?scope=" + urllib.parse.quote(f"repository:{image.split('/', 1)[1]}:pull"))["token"]
    accept = ", ".join(["application/vnd.oci.image.index.v1+json", "application/vnd.docker.distribution.manifest.list.v2+json",
                        "application/vnd.docker.distribution.manifest.v2+json", "application/vnd.oci.image.manifest.v1+json"])
    try:
        return fetch(f"https://public.ecr.aws/v2/{image.split('/', 1)[1]}/manifests/{tag}",
                     {"Authorization": f"Bearer {token}", "Accept": accept}, method="HEAD")[0] == 200
    except urllib.error.HTTPError:
        return False

def newest_image(pin):
    shape, repo = tag_shape(pin["version"]), hub_repo(pin["image"])
    if not shape or not repo:
        return None
    filt = shape[1] or f"{shape[2]}."
    tags, url = [], (f"https://hub.docker.com/v2/namespaces/{repo.split('/')[0]}/repositories/{repo.split('/')[1]}/tags"
                     f"?page_size=100&ordering=last_updated&name={urllib.parse.quote(filt)}")
    for _ in range(3):
        page = fetch_json(url)
        tags += [t.get("name", "") for t in page.get("results") or []]
        url = page.get("next")
        if not url:
            break
    fits = sorted({t for t in tags if tag_shape(t) == shape} | {pin["version"]}, key=semver, reverse=True)
    for tag in fits[:5]:
        if tag == pin["version"] or not pin["image"].startswith("public.ecr.aws/") or ecr_has(pin["image"], tag):
            return tag
    return pin["version"]

def newest(found):
    """{key: {"old", "new", ...}} for every pin that has a newer release, and the keys that could not be looked up."""
    changes, missed, cache = {}, [], {}
    for p in found:
        if p["key"] in changes or p["key"] in cache:
            continue
        try:
            if p["kind"] == "agent":
                new, digest = newest_agent(p)
                if new != p["version"] and not digest:
                    digest = jar_sha256(p, new)
                cache[p["key"]] = (new, digest)
            elif p["kind"] == "chart":
                cache[p["key"]] = (newest_chart(p), None)
            else:
                cache[p["key"]] = (newest_image(p), None)
        except Exception as e:
            print(f"::warning title=recheck::could not look up the newest {p['key']}: {' '.join(str(e).split())[:160]}")
            missed.append(p["key"])
            cache[p["key"]] = (None, None)
        new, digest = cache[p["key"]]
        if new and semver(new) > semver(p["version"]):
            changes[p["key"]] = {"old": p["version"], "new": new, **({"sha256": digest} if digest else {})}
    return changes, missed

def apply(files, found, changes):
    """The lab's files with each changed pin replaced where it was read, and an agent's checksum with it."""
    files = [dict(f) for f in files]
    by_path = {f["path"]: f for f in files}
    for p in found:
        ch = changes.get(p["key"])
        if not ch or p["version"] != ch["old"]:
            continue
        if p["kind"] == "image":
            for f in files:
                f["content"] = re.sub(re.escape(f"{p['image']}:{ch['old']}") + r"(?![\w.-])", f"{p['image']}:{ch['new']}", f["content"])
            continue
        f = by_path[p["path"]]
        lines = f["content"].split("\n")
        if p["kind"] == "agent":
            lines[p["line"]] = re.sub(rf"/download/v?{re.escape(ch['old'])}/", f"/download/v{ch['new']}/", lines[p["line"]])
        else:
            lines[p["line"]] = re.sub(rf"(?<![\d.]){re.escape(ch['old'])}(?![\d.])", ch["new"], lines[p["line"]], count=1)
        f["content"] = "\n".join(lines)
    agent = next((p for p in found if p["kind"] == "agent" and changes.get("agent", {}).get("sha256")), None)
    if agent:                                      # a lab that checks the jar's sha256 must check the new jar's
        for f in files:
            if re.search(r"\b[0-9a-f]{64}\b", f["content"]) and AGENT_RX.search(f["content"]):
                f["content"] = re.sub(r"\b[0-9a-f]{64}\b", changes["agent"]["sha256"], f["content"], count=1)
    return files

def redact(text):
    text = re.sub(r"\b\d{12}\b", "<account-id>", str(text or ""))
    text = re.sub(r"\b(?:AKIA|ASIA)[A-Z0-9]{16}\b", "<access-key>", text)
    return re.sub(r"(?i)\b(token|password|secret)(\s*[:=]\s*)\S+", r"\1\2<redacted>", text)

def failure(log):
    """(step, error lines) from a check's output: the last '== ' heading before the failure, and the lines that say why."""
    lines = [l.rstrip() for l in redact(log).split("\n") if l.strip()]
    stop = next((i for i in range(len(lines) - 1, -1, -1) if "CHECK FAILED" in lines[i]), len(lines) - 1)
    step = next((lines[i].strip("= ").strip() for i in range(stop, -1, -1) if lines[i].startswith("== ")), "")
    near = lines[max(0, stop - 40):stop + 1]
    picked = [l for l in near if FAILED_LINE.search(l)][-10:] or near[-10:]
    return step[:160] or "unknown", [l[:240] for l in picked]


# ---------- labs in the calling repo ----------
def labs(root):
    """Every lab folder (one with a check.sh, or a README.md) directly under root, by name."""
    root = pathlib.Path(root)
    return sorted(p.name for p in root.iterdir() if p.is_dir() and re.fullmatch(r"[a-z0-9][a-z0-9._-]{0,100}", p.name)
                  and ((p / "check.sh").is_file() or (p / "README.md").is_file()))

def lab_files(root, lab):
    """The files a check needs: scripts and config, not saved evidence."""
    base = pathlib.Path(root) / lab
    out = []
    for p in sorted(base.rglob("*")):
        rel = p.relative_to(base).as_posix()
        if p.is_file() and not rel.startswith("evidence/") and SAFE.fullmatch(rel):
            out.append({"path": rel, "content": p.read_text(errors="replace")})
    return out

def left_out(root, lab):
    """Files of the lab that its check won't get (a folder or type lab_files doesn't copy). A check that needs one of
    them would test nothing, so the plan names them in the run."""
    base = pathlib.Path(root) / lab
    kept = {f["path"] for f in lab_files(root, lab)}
    every = {p.relative_to(base).as_posix() for p in base.rglob("*") if p.is_file() and not p.name.startswith(".")}
    return sorted(f for f in every - kept if not f.startswith("evidence/"))

def title(root, lab):
    readme = pathlib.Path(root) / lab / "README.md"
    if readme.is_file():
        m = re.search(r"^#\s+(.+)$", readme.read_text(errors="replace"), re.M)
        if m:
            return re.sub(r"[`*_\[\]]", "", m[1]).strip()[:160]
    return lab

def plan(root, changed=None):
    out = []
    for lab in labs(root):
        if changed is not None and not any(c.startswith(f"{root.rstrip('/')}/{lab}/") for c in changed):
            continue
        has_check = (pathlib.Path(root) / lab / "check.sh").is_file()
        found = pins(lab_files(root, lab)) if has_check else []
        if has_check and left_out(root, lab):
            print(f"::warning title=lab files::{lab}: its check runs without {', '.join(left_out(root, lab))[:300]}")
        changes, missed = newest(found) if found else ({}, [])
        out.append({"lab": lab, "title": title(root, lab), "has_check": has_check, "pinned": versions(found),
                    "newest": versions(found, changes), "changes": changes, "missed": missed})
    return out

def matrix(planned):
    rows = []
    for a in planned:
        if a["has_check"]:
            rows.append({"lab": a["lab"], "set": "pinned"})
            if a["changes"]:
                rows.append({"lab": a["lab"], "set": "newest"})
    return rows

def prepare(root, entry, which, dest):
    files = lab_files(root, entry["lab"])
    if which == "newest":
        files = apply(files, pins(files), entry["changes"])
    dest = pathlib.Path(dest)
    for f in files:
        target = dest / f["path"]
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(f["content"])
        if target.suffix == ".sh":
            target.chmod(0o755)

def outcome(lab, which, result, log):
    """result is the check step's outcome. Only success and failure are verdicts; a check that was cancelled or ran out
    of time has no result (passed None), so the page never calls a lab broken because the runner stopped it. Nor does a
    check that says it can't start here (its last line is "cannot run here: <what it needs>") or one that a download server
    turned away. The workflow runs a failed check twice, so a failure here is the second in a row."""
    passed = {"success": True, "failure": False}.get(result)
    last = (log.strip().splitlines() or [""])[-1]
    if passed is False and "CHECK FAILED" not in log and NO_DOWNLOAD.search(log):
        return {"lab": lab, "set": which, "passed": None, "step": "a download server refused the runner"}
    if passed is False and last.startswith("cannot run here: "):
        return {"lab": lab, "set": which, "passed": None, "step": "couldn't start on this runner"}
    step = "" if passed else ("didn't finish in time" if passed is None else failure(log)[0])
    return {"lab": lab, "set": which, "passed": passed, "step": step}

def collect(planned, results, previous, run, commit, trigger, today):
    """The saved results with this run's labs replaced. Labs that weren't run keep their last result; labs that no
    longer exist are dropped."""
    by = {(r["lab"], r["set"]): r for r in results}
    labs_now = previous.get("labs") or {}
    for a in planned:
        rec = {"title": a["title"], "has_check": a["has_check"], "date": today, "run": run, "commit": commit,
               "trigger": trigger}
        if a["has_check"]:
            p = by.get((a["lab"], "pinned"))
            rec["pinned"] = {"versions": a["pinned"], "passed": p["passed"] if p else None, "step": (p or {}).get("step", "")}
            if a["changes"]:
                n = by.get((a["lab"], "newest"))
                rec["newest"] = {"versions": a["newest"], "passed": n["passed"] if n else None, "step": (n or {}).get("step", "")}
            else:
                rec["newest"] = {"same_as_pinned": True}
        labs_now[a["lab"]] = rec
    return {"updated": today, "labs": dict(sorted(labs_now.items()))}

def output(**kv):
    path = os.environ.get("GITHUB_OUTPUT")
    if path:
        with open(path, "a") as f:
            for k, v in kv.items():
                f.write(f"{k}={v}\n")

def main(argv):
    cmd, args = argv[0], argv[1:]
    if cmd == "plan":
        changed = None
        if len(args) > 2 and pathlib.Path(args[2]).is_file():
            changed = [l.strip() for l in pathlib.Path(args[2]).read_text().split("\n") if l.strip()]
        planned = plan(args[0], changed)
        pathlib.Path(args[1]).write_text(json.dumps(planned, indent=1))
        rows = matrix(planned)
        print(f"{len(planned)} labs, {len(rows)} checks to run")
        output(matrix=json.dumps(rows), checks=len(rows), labs=len(planned))
    elif cmd == "prepare":
        planned = json.loads(pathlib.Path(args[1]).read_text())
        entry = next(a for a in planned if a["lab"] == args[2])
        prepare(args[0], entry, args[3], args[4])
        print("\n".join(f"{k}: {v}" for k, v in (entry["newest"] if args[3] == "newest" else entry["pinned"]).items()))
    elif cmd == "outcome":
        log = pathlib.Path(args[3]).read_text(errors="replace") if pathlib.Path(args[3]).is_file() else ""
        pathlib.Path(args[4]).write_text(json.dumps(outcome(args[0], args[1], args[2], log)))
    elif cmd == "collect":
        planned = json.loads(pathlib.Path(args[0]).read_text())
        results = [json.loads(p.read_text()) for p in sorted(pathlib.Path(args[1]).glob("*.json"))]
        prev = {}
        if args[2] != "-" and pathlib.Path(args[2]).is_file():
            try:
                prev = json.loads(pathlib.Path(args[2]).read_text())
            except ValueError:
                prev = {}
        run = f"{os.environ.get('GITHUB_SERVER_URL', 'https://github.com')}/{os.environ.get('GITHUB_REPOSITORY', '')}/actions/runs/{os.environ.get('GITHUB_RUN_ID', '0')}"
        trigger = "weekly" if os.environ.get("GITHUB_EVENT_NAME") == "schedule" else "commit"
        done = collect(planned, results, prev, run, os.environ.get("GITHUB_SHA", "")[:12], trigger,
                       datetime.date.today().isoformat())
        pathlib.Path(args[3]).write_text(json.dumps(done, indent=1) + "\n")
        print(f"{len(done['labs'])} labs in the results file")
    else:
        raise SystemExit(f"unknown command {cmd}")

if __name__ == "__main__":
    main(sys.argv[1:])
