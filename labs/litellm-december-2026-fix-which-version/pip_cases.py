"""pip side of the lab. Runs in python:3.12-slim. Writes /out/pip.tsv and one log per case."""
import json, re, shutil, subprocess, sys, time
from concurrent.futures import ThreadPoolExecutor

sys.path.insert(0, "/lab")
from state import state

PROXY = "litellm[proxy]"
FIXED = "litellm[proxy]>=1.114.1"
# package as you'd install it, package with its LiteLLM part, do the two real installs as well?
PKGS = [
    ("crewai", "crewai[litellm]", True),
    ("google-adk", "google-adk[extensions]", True),
    ("instructor", "instructor[litellm]", True),
    ("aider-chat", "aider-chat", True),
    ("strands-agents", "strands-agents[litellm]", True),
    ("openai-agents", "openai-agents[litellm]", True),
    ("pr-agent", "pr-agent", False),
    ("mem0ai", "mem0ai[llms]", False),
    ("camel-ai", "camel-ai[model-platforms]", False),
    ("openhands-ai", "openhands-ai", False),
    ("smolagents", "smolagents[litellm]", False),
    ("dspy", "dspy[litellm]", False),
    ("langchain-litellm", "langchain-litellm", False),
    ("mini-swe-agent", "mini-swe-agent", False),
]
rows = []


def sh(cmd, log, timeout=420):
    t = time.time()
    try:
        p = subprocess.run(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=timeout)
        rc, out = p.returncode, p.stdout
    except subprocess.TimeoutExpired as e:
        rc, out = "timeout", (e.stdout or b"").decode(errors="ignore") if isinstance(e.stdout, bytes) else (e.stdout or "")
    keep = [l for l in out.splitlines() if re.search(r"litellm|error|conflict|warn|incompatible|requires", l, re.I)]
    with open(f"/out/logs/{log}.txt", "a") as f:
        f.write(f"$ {' '.join(cmd)}\nexit {rc}, {time.time()-t:.0f} s\n" + "\n".join(x[:600] for x in keep[-25:]) + "\n\n")
    return rc, out


def name(s):
    return re.sub(r"[^a-z0-9]+", "-", s.lower()).strip("-")


def add(pkg, case, rc, ver, note=""):
    r = (pkg, case, str(rc), ver or "none", state(ver) if ver else "-", note)
    rows.append(r)
    print("\t".join(r), flush=True)


def dry(pkg, case, *reqs):
    tag = name(pkg + "-" + case)
    rep = f"/tmp/{tag}.json"
    rc, out = sh([sys.executable, "-m", "pip", "install", "--dry-run", "--ignore-installed", "--report", rep, *reqs], tag)
    ver = pv = None
    if rc == 0:
        for i in json.load(open(rep))["install"]:
            n = i["metadata"]["name"].lower().replace("_", "-")
            if n == "litellm":
                ver = i["metadata"]["version"]
            if n == pkg:
                pv = i["metadata"]["version"]
    add(pkg, case, rc, ver, f"{pkg} {pv}" if pv else "")


def uvdry(pkg, case, *reqs):
    tag = name(pkg + "-" + case)
    inp = f"/tmp/{tag}.in"
    open(inp, "w").write("\n".join(reqs) + "\n")
    rc, out = sh(["uv", "pip", "compile", "--python-version", "3.12", "--no-annotate", "--no-header", inp], tag)
    m = re.search(r"^litellm==(\S+)", out, re.M)
    p = re.search(rf"^{re.escape(pkg)}==(\S+)", out, re.M)
    add(pkg, case, rc, m.group(1) if m and rc == 0 else None, f"{pkg} {p.group(1)}" if p and rc == 0 else "")


def installed(py):
    p = subprocess.run([py, "-c", "import importlib.metadata as m;print(m.version('litellm'))"], capture_output=True, text=True)
    return p.stdout.strip() or None


def real(pkg, full):
    d = f"/tmp/env-{pkg}"
    for case, first, second in (
        ("proxy is there, then the package is installed", [PROXY], [full]),
        ("package is there, then the proxy is upgraded", [full], ["-U", PROXY]),
    ):
        tag = name(pkg + "-" + case)
        shutil.rmtree(d, ignore_errors=True)
        subprocess.run([sys.executable, "-m", "venv", d], check=True)
        py = d + "/bin/python"
        sh([py, "-m", "pip", "install", "-q", "-U", "pip"], tag)
        pip = [py, "-m", "pip", "install", "--no-compile", "--progress-bar", "off"]
        rc1, _ = sh(pip + first, tag, 600)
        before = installed(py)
        rc2, out = sh(pip + second, tag, 600)
        after = installed(py)
        warn = "pip names a conflict" if "incompatible" in out or "dependency resolver" in out else "no conflict named"
        rc3, _ = sh([py, "-m", "pip", "check"], tag)
        rc4, ver = sh([d + "/bin/litellm", "--version"], tag, 120)
        cli = re.search(r"(\d+\.\d+\.\d+)", ver)
        add(pkg, case, f"{rc1},{rc2}", after, f"before {before}; {warn}; pip check {rc3}; litellm --version {cli.group(1) if cli else 'no answer, exit ' + str(rc4)}")
    shutil.rmtree(d, ignore_errors=True)


def one(p):
    pkg, full, do_real = p
    if full != pkg:
        dry(pkg, "the package alone, no extra", pkg)
    dry(pkg, "the package with its LiteLLM part", full)
    dry(pkg, "proxy and package in one pip install", PROXY, full)
    dry(pkg, "the same, asking for 1.114.1 or newer", FIXED, full)
    uvdry(pkg, "proxy and package together, uv", PROXY, full)
    if do_real:
        real(pkg, full)


dry("litellm", "only the proxy, fresh", PROXY)
with ThreadPoolExecutor(4) as ex:
    list(ex.map(one, PKGS))
order = {"litellm": -1, **{p[0]: i for i, p in enumerate(PKGS)}}
rows.sort(key=lambda r: order[r[0]])
with open("/out/pip.tsv", "w") as f:
    f.write("package\tcase\texit\tlitellm you get\tstate\tnote\n")
    f.writelines("\t".join(r) + "\n" for r in rows)
