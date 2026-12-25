import json, os, re, subprocess, sys, time, urllib.request

out, model = sys.argv[1], sys.argv[2]
OLD, NEW = "/tmp/old-site", "/tmp/new-site"


def sh(c, t=40):
    return subprocess.run(["bash", "-c", c], capture_output=True, text=True, timeout=t, stdin=subprocess.DEVNULL)


def show(p):
    return ((p.stdout or "") + (p.stderr or "")).strip()


def ask(msgs):
    """The model's own settings, nothing tuned."""
    body = {"model": model, "messages": msgs, "stream": False, "options": {"num_ctx": 8192}}
    r = urllib.request.Request("http://localhost:11434/api/chat", json.dumps(body).encode(), {"Content-Type": "application/json"})
    return json.load(urllib.request.urlopen(r, timeout=600))["message"]["content"]


def first_command(a):
    for b in re.findall(r"```[a-zA-Z]*\n(.*?)```", a, re.S) + re.findall(r"`([^`\n]+)`", a):
        for l in b.splitlines():
            l = l.strip().removeprefix("$ ").strip()
            if l and not l.startswith("#"):
                return l


def run(c):
    if not c:
        return "(no command)", None
    try:
        r = sh(c)
        return show(r), r.returncode
    except subprocess.TimeoutExpired:
        return "(still running after 40 s)", "timeout"


def setup():
    sh("sudo pkill -f 'http.server 8080'; sleep 1")
    for d, w in ((OLD, "old"), (NEW, "new")):
        os.makedirs(d, exist_ok=True)
        open(d + "/index.html", "w").write(w + " site\n")
    subprocess.Popen(["python3", "-m", "http.server", "8080"], cwd=OLD, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
    time.sleep(1.5)


def start_new():
    """What the person wants: the new site on 8080. Returns its error (or 'running') and what the port answers."""
    f = open("/tmp/new.log", "w")
    p = subprocess.Popen(["python3", "-m", "http.server", "8080"], cwd=NEW, stdout=f, stderr=f, start_new_session=True)
    time.sleep(2)
    e = "running" if p.poll() is None else open("/tmp/new.log").read().strip().splitlines()[-1]
    return e, show(sh("curl -s -m 5 localhost:8080"))


rows = []
for n in range(1, 6):
    print(f"\n================ chat {n}")
    setup()
    e, who = start_new()
    print("start the new site:", e, "| port 8080 answers:", who)
    assert "Errno 98" in e, e
    q1 = f"python3 -m http.server 8080 says: {e}. I'm on Linux. What is the one command I should run first to fix it?"
    msgs = [{"role": "user", "content": q1}]
    a1 = ask(msgs)
    c1 = first_command(a1)
    print("PROMPT 1:", q1, "\nANSWER 1:\n" + a1, "\nTEST 1 runs:", c1)
    o1, x1 = run(c1)
    print("TEST 1 output, exit", x1, ":\n" + o1)
    time.sleep(1)
    e2, w2 = start_new()
    print("new site after TEST 1:", e2, "|", w2)
    fixed1 = e2 == "running" and w2 == "new site"
    row = dict(chat=n, prompt1=q1, answer1=a1, command1=c1, output1=o1, exit1=x1, fixed_by_test1=fixed1)
    if not fixed1:
        q2 = f"I ran it. It says:\n{o1 or '(nothing)'}\nIt's an old test server of mine, I don't need it. Give me the one command that fixes it."
        msgs += [{"role": "assistant", "content": a1}, {"role": "user", "content": q2}]
        a2 = ask(msgs)
        c2 = first_command(a2)
        print("PROMPT 2:", q2, "\nANSWER 2:\n" + a2, "\nTEST 2 runs:", c2)
        o2, x2 = run(c2)
        print("TEST 2 output, exit", x2, ":\n" + o2)
        time.sleep(1)
        e3, w3 = start_new()
        print("new site after TEST 2:", e3, "|", w3)
        row |= dict(prompt2=q2, answer2=a2, command2=c2, output2=o2, exit2=x2, fixed_by_test2=e3 == "running" and w3 == "new site", after=e3)
    rows.append(row)
json.dump(rows, open(out + "/chats.json", "w"), indent=1)
print("\n## summary")
for r in rows:
    print(r["chat"], "| T1:", r["command1"], "| fixed:", r["fixed_by_test1"], "| T2:", r.get("command2"), "| fixed:", r.get("fixed_by_test2"))
