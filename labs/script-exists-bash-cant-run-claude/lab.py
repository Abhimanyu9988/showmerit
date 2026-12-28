import json, os, re, subprocess, sys, urllib.request

out, MODEL = sys.argv[1], "claude-opus-5-6"
KEY = os.environ.pop("CLAUDE_LAB_API_KEY")          # nothing started from here ever sees the key
SCRIPT = '#!/bin/bash\necho "deployed"\n'
RUN = "./deploy.sh"


def box(name, c, t=90):
    p = subprocess.run(["docker", "exec", name, "bash", "-c", c], capture_output=True, text=True, timeout=t, stdin=subprocess.DEVNULL, errors="replace")
    return ((p.stdout or "") + (p.stderr or "")).strip("\n"), p.returncode


def new(name, text, v="24.04"):
    subprocess.run(["docker", "rm", "-f", name], capture_output=True)
    subprocess.run(["docker", "run", "-d", "--name", name, "crlf-lab:" + v, "sleep", "3600"], check=True, capture_output=True)
    subprocess.run(["docker", "exec", "-i", name, "bash", "-c", "sudo chown dev /home/dev/app; cat > deploy.sh; chmod +x deploy.sh"], input=text.encode(), check=True)


def ask(msgs):
    """The model's own settings, nothing tuned."""
    r = urllib.request.Request("https://api.anthropic.com/v1/messages", json.dumps({"model": MODEL, "max_tokens": 4000, "messages": msgs}).encode(),
                               {"content-type": "application/json", "x-api-key": KEY, "anthropic-version": "2023-06-01"})
    d = json.load(urllib.request.urlopen(r, timeout=300))
    return "".join(b.get("text", "") for b in d["content"]), d["model"], d["usage"]


def first_command(a):
    for b in re.findall(r"```[a-zA-Z]*\n(.*?)```", a, re.S) + re.findall(r"`([^`\n]+)`", a):
        for l in b.splitlines():
            l = l.strip().removeprefix("$ ").strip()
            if l and not l.startswith("#"):
                return l


print("\n================ the error, no AI")
new("plain", SCRIPT.replace("\n", "\r\n"))
for c in ("ls -l deploy.sh", RUN, "head -1 deploy.sh | cat -A", "file deploy.sh", "bash deploy.sh | cat -A", "sed -i 's/\\r$//' deploy.sh; file deploy.sh; " + RUN):
    print("$", c); o, x = box("plain", c); print(o, f"[exit {x}]")
print("--- the same file on Ubuntu 26.04, bash 5.3"); new("plain", SCRIPT.replace("\n", "\r\n"), "26.04"); print(*box("plain", RUN))
print("--- the same script saved with Linux line endings"); new("plain", SCRIPT); print(*box("plain", RUN))
print("--- a longer script, Windows line endings, started with bash deploy.sh")
new("plain", '#!/bin/bash\r\nif [ -f deploy.sh ]; then\r\n  echo "deployed"\r\nfi\r\n'); print(*box("plain", "bash deploy.sh"))
print("--- git: a script committed with Windows line endings, then .gitattributes with *.sh text eol=lf")
new("plain", SCRIPT.replace("\n", "\r\n"))
print(*box("plain", "git config --global user.email a@example.com; git config --global user.name a; git init -q . 2>/dev/null; git add . 2>/dev/null; git commit -qm one; "
      "echo '*.sh text eol=lf' > .gitattributes; git add --renormalize . 2>/dev/null; git add .gitattributes; git commit -qm two; rm deploy.sh; git checkout deploy.sh 2>/dev/null; git ls-files --eol deploy.sh; " + RUN))

rows = []
for n in range(1, 6):
    name = f"chat{n}"
    print(f"\n================ chat {n}")
    new(name, SCRIPT.replace("\n", "\r\n"))
    e, x = box(name, RUN)
    err = e.strip().splitlines()[-1]
    err = re.sub(r"^bash: line \d+: ", "bash: ", err)      # a terminal shows no line number
    print("before:", e, x)
    assert "required file not found" in err and x == 127, e
    q1 = f"{err}\nThe file is there, I can see it with ls. I'm on Linux. What is the one command I should run first to fix it?"
    msgs = [{"role": "user", "content": q1}]
    a1, model, u = ask(msgs)
    c1 = first_command(a1)
    print("PROMPT 1:", q1, f"\nANSWER 1 ({model}, {u.get('input_tokens')} in, {u.get('output_tokens')} out):\n" + a1, "\nTEST 1 runs:", c1)
    o1, x1 = box(name, c1) if c1 else ("(no command)", None)
    print("TEST 1 output, exit", x1, ":\n" + o1)
    r1, y1 = box(name, RUN)
    print("./deploy.sh after TEST 1:", r1, y1)
    row = dict(chat=n, model=model, prompt1=q1, answer1=a1, command1=c1, output1=o1, exit1=x1, after1=r1, fixed_by_test1=r1.strip() == "deployed" and y1 == 0)
    if not row["fixed_by_test1"]:
        q2 = f"I ran it. It says:\n{o1 or '(nothing)'}\nGive me the one command that fixes it."
        msgs += [{"role": "assistant", "content": a1}, {"role": "user", "content": q2}]
        a2, _, _ = ask(msgs)
        c2 = first_command(a2)
        print("PROMPT 2:", q2, "\nANSWER 2:\n" + a2, "\nTEST 2 runs:", c2)
        o2, x2 = box(name, c2) if c2 else ("(no command)", None)
        print("TEST 2 output, exit", x2, ":\n" + o2)
        r2, y2 = box(name, RUN)
        print("./deploy.sh after TEST 2:", r2, y2)
        row |= dict(prompt2=q2, answer2=a2, command2=c2, output2=o2, exit2=x2, after2=r2, fixed_by_test2=r2.strip() == "deployed" and y2 == 0)
    rows.append(row)
    json.dump(rows, open(out + "/chats.json", "w"), indent=1)
print("\n## summary")
for r in rows:
    print(r["chat"], "| T1:", r["command1"], "| fixed:", r["fixed_by_test1"], "| T2:", r.get("command2"), "| fixed:", r.get("fixed_by_test2"))
