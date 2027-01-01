"""The eight saved answers of run 53140472337 (chats/), TEST 2 only: every new Python line, whole, run as given.
That run's script cut two of the lines short at a bracket inside a comment, which was our mistake, not the model's."""
import pathlib, re, sys, time

src = open("lab.py").read()
ns = {}
exec(src[:src.index("s3.create_bucket(")].replace("out, model = sys.argv[1], sys.argv[2]", ""), ns)
s3, get, LINE = ns["s3"], ns["get"], ns["LINE"]
s3.create_bucket(Bucket="reports")
s3.put_object(Bucket="reports", Key="report.txt", Body=b"December report\n")
old, rows = ns["make"](LINE), []
for f in sorted(pathlib.Path("chats").glob("*.md")):
    t = f.read_text()
    l = ns["new_line"](t[t.index("ANSWER 2:"):t.rindex("TEST 2 uses:")])
    print("==", f.stem, "\n" + str(l))
    rows.append((f.stem, ns["make"](l)))
time.sleep(75)
print("old link after 75 s:", get(old).replace("\n", " ")[:160])
for n, u in rows:
    o = get(u)
    print(n, "| new link after 75 s:", o.replace("\n", " ")[:160], "| PASS" if "December report" in o else "| FAIL")
