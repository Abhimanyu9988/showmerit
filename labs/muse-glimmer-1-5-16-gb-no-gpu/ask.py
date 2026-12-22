"""Ask a running llama.cpp server one question at a time, streaming, and write down when words arrive.

ask.py <base url> <out folder> <file label> <seconds per answer> <question> [<question> ...]
A question is "pod" (80 words about Kubernetes pods) or a task of our December test, whose answer is checked by code.
"""
import json, pathlib, re, sys, time, urllib.request
base, out, label, limit, names = sys.argv[1], pathlib.Path(sys.argv[2]), sys.argv[3], float(sys.argv[4]), sys.argv[5:]
here = pathlib.Path(__file__).resolve().parent
sys.argv = ["run.py", str(out)]
sys.path.insert(0, str(here.parent / "claude-fable-5-2-vs-opus-sonnet-haiku-8-devops-tasks"))
from run import TASKS  # the same questions and the same checks as in December
for n in names:
    q = TASKS[n]["prompt"] if n in TASKS else "Explain in about 80 words what a Kubernetes pod is."
    body = {"messages": [{"role": "user", "content": q}], "temperature": 0, "seed": 1, "max_tokens": 3000,
            "reasoning_effort": "low", "stream": True}
    t0, first, first_answer, chunks, think, text, stop, timing = time.time(), None, None, 0, "", "", "cut off at the time limit", {}
    try:
        r = urllib.request.urlopen(urllib.request.Request(base + "/v1/chat/completions", json.dumps(body).encode(),
                                   {"content-type": "application/json"}), timeout=limit)
        for line in r:
            if line.startswith(b"data: {"):
                d = json.loads(line[6:])
                timing = d.get("timings") or timing
                c = (d.get("choices") or [{}])[0]
                piece = c.get("delta", {})
                a, b = piece.get("reasoning_content") or "", piece.get("content") or ""
                if a or b:
                    first = first or time.time(); chunks += 1; think += a; text += b
                    if b and not first_answer: first_answer = time.time()
                stop = c.get("finish_reason") or stop
            if time.time() - t0 > limit:
                break
        r.close()
    except Exception as e:
        stop = f"{type(e).__name__}"
    secs = time.time() - t0
    ok = "-"
    if n in TASKS:
        found = re.findall(r"<answer>(.*?)</answer>", text, re.S)
        try:
            ok = "correct" if found and TASKS[n]["check"](found[-1])[0] else "not correct or no answer"
        except Exception as e:
            ok = f"not correct ({type(e).__name__})"
    rate = round((chunks - 1) / (time.time() - first), 2) if first and chunks > 1 else 0
    rate = round(timing["predicted_per_second"], 2) if timing.get("predicted_per_second") else rate
    row = [label, n, stop, ok, round(first - t0, 1) if first else "-", round(first_answer - t0, 1) if first_answer else "-",
           round(secs, 1), timing.get("predicted_n", chunks), rate, len(think.split()), len(text.split())]
    with open(out / "answers.tsv", "a") as f:
        f.write("\t".join(map(str, row)) + "\n")
    (out / f"answer-{label}-{n}.txt").write_text(f"[thinking]\n{think}\n\n[answer]\n{text}\n")
    print(*row, sep=" | ", flush=True)
