import json, re, subprocess, sys, time, urllib.request
import boto3
from botocore.config import Config

out, model = sys.argv[1], sys.argv[2]
CFG = Config(signature_version="s3v4", s3={"addressing_style": "path"})
s3 = boto3.client("s3", endpoint_url="http://localhost:9000", config=CFG)
LINE = 'url = s3.generate_presigned_url("get_object", Params={"Bucket": "reports", "Key": "report.txt"}, ExpiresIn=60)'


def sh(c, t=40):
    try:
        r = subprocess.run(["bash", "-c", c], capture_output=True, text=True, timeout=t, stdin=subprocess.DEVNULL)
        return ((r.stdout or "") + (r.stderr or "")).strip(), r.returncode
    except subprocess.TimeoutExpired:
        return "(still running after 40 s)", "timeout"


def get(u):
    o, _ = sh(f"curl -s -m 15 -w '\\nHTTP %{{http_code}}' '{u}'")
    return o


def ask(msgs):
    """The model's own settings, nothing tuned."""
    body = {"model": model, "messages": msgs, "stream": False, "options": {"num_ctx": 8192}}
    r = urllib.request.Request("http://localhost:11434/api/chat", json.dumps(body).encode(), {"Content-Type": "application/json"})
    return json.load(urllib.request.urlopen(r, timeout=900))["message"]["content"]


def code(a):
    for b in re.findall(r"```[a-zA-Z]*\n(.*?)```", a, re.S) + re.findall(r"`([^`\n]+)`", a):
        yield b


def first_command(a):
    for b in code(a):
        for l in b.replace("\\\n", " ").splitlines():
            l = l.strip().removeprefix("$ ").strip()
            if l and not l.startswith("#"):
                return l


def new_line(a):
    """The first code in the answer that makes a link, as given; or only an ExpiresIn value, put into our own line."""
    for b in code(a):
        m = re.search(r"(?:\w+\s*=\s*)?s3\.generate_presigned_url\(.*?\)\s*(?:#.*)?$", b.strip(), re.S | re.M)
        if m and "".join(m.group(0).split()) != "".join(LINE.split()):   # skip our own line when the answer quotes it back
            return m.group(0)
    m = re.search(r"ExpiresIn\s*=\s*([0-9*\s]+)", a)
    return LINE.replace("ExpiresIn=60", "ExpiresIn=" + m.group(1).strip()) if m else None


def make(line):
    ns = {"s3": s3}
    exec(line if re.match(r"\w+\s*=", line) else "url = " + line, ns)
    return next(v for k, v in ns.items() if k != "s3" and isinstance(v, str) and v.startswith("http"))


s3.create_bucket(Bucket="reports")
s3.put_object(Bucket="reports", Key="report.txt", Body=b"December report\n")
url = make(LINE)
t0 = time.time()
print("our line:", LINE)
print("the link:", url)
print("right away:", get(url))
time.sleep(70)
err = get(url)
print(f"after {time.time()-t0:.0f} s:", err)
assert "Request has expired" in err, err
long = url.replace("X-Amz-Expires=60", "X-Amz-Expires=3600")
edited = get(long)
print("same link, X-Amz-Expires edited by hand to 3600:", edited)

# real Amazon S3, only to compare the error: AWS's published example key, a link that ran out an hour ago
import datetime
from unittest import mock
import botocore.auth
real = boto3.client("s3", region_name="us-east-1", endpoint_url="https://s3.us-east-1.amazonaws.com", aws_access_key_id="AKIAIOSFODNN7EXAMPLE",
                    aws_secret_access_key="wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY", config=Config(signature_version="s3v4"))
q = real.generate_presigned_url("get_object", Params={"Bucket": "noaa-ghcn-pds", "Key": "ghcnd-countries.txt"}, ExpiresIn=1)
time.sleep(3)
amazon = get(q)
print("real Amazon S3, example key, expired link:", amazon)

# the same expired link in curl, with and without quotes around it
print("expired link, in quotes:", get(url))
print("expired link, no quotes:", sh(f"curl -s -w '\\nHTTP %{{http_code}}\\n' {url}")[0])
print("real Amazon S3, no quotes:", sh(f"curl -s -w '\\nHTTP %{{http_code}}\\n' {q}")[0])

msg = "AccessDenied: Request has expired"
rows = []
for n in range(1, 5):
    print(f"\n================ chat {n}")
    q1 = f"This S3 link worked a minute ago. Now curl says: {msg}. The link: {url}\nWhat is the one command I should run first to find out why?"
    msgs = [{"role": "user", "content": q1}]
    a1 = ask(msgs)
    c1 = first_command(a1)
    o1, x1 = sh(c1) if c1 else ("(no command)", None)
    print("PROMPT 1:", q1, "\nANSWER 1:\n" + a1, "\nTEST 1 runs:", c1, "\nTEST 1 output, exit", x1, ":\n" + o1)
    q2 = f"I ran it. It says:\n{o1[:1500] or '(nothing)'}\nI make the link in Python with this line:\n{LINE}\nI want the link to work for one hour. Give me the one line to use instead."
    msgs += [{"role": "assistant", "content": a1}, {"role": "user", "content": q2}]
    a2 = ask(msgs)
    l2 = new_line(a2)
    print("PROMPT 2:", q2, "\nANSWER 2:\n" + a2, "\nTEST 2 uses:", l2)
    try:
        u2 = make(l2)
    except Exception as e:
        u2 = None
        print("TEST 2: the line doesn't run:", repr(e))
    rows.append(dict(chat=n, prompt1=q1, answer1=a1, command1=c1, output1=o1, exit1=x1, prompt2=q2, answer2=a2, line2=l2, url2=u2, made=time.time()))
time.sleep(max(0, 70 - (time.time() - rows[-1]["made"])))
print("\n## TEST 2: every new link, opened at least 70 seconds after it was made; then the old link")
for r in rows:
    r["open2"] = get(r["url2"]) if r["url2"] else "(no link)"
    r["age2"] = round(time.time() - r["made"])
    r["ok2"] = "December report" in r["open2"]
    print(r["chat"], "| T1:", r["command1"], "| T2:", r["line2"], "| after", r["age2"], "s:", r["open2"].replace("\n", " "), "| PASS" if r["ok2"] else "| FAIL")
print("old link:", get(url))
json.dump(dict(line=LINE, url=url, error=err, edited=edited, amazon=amazon, rows=rows), open(out + "/chats.json", "w"), indent=1)
