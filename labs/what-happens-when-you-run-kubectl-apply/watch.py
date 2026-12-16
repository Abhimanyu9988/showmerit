#!/usr/bin/env python3
"""Watch Deployments, ReplicaSets and Pods of one app; print each change with milliseconds since start."""
import json, subprocess, sys, threading, time
ns, app, out = sys.argv[1], sys.argv[2], open(sys.argv[3], "w", buffering=1)
t0, lock, seen = time.time(), threading.Lock(), set()
print(f"epoch_ms={int(t0*1000)}", file=out)
def say(*a):
    line = " ".join(str(x) for x in a)
    with lock:
        if line in seen: return
        seen.add(line); print(f"{int((time.time()-t0)*1000):>7} ms  {line}", file=out)
def run(kind):
    p = subprocess.Popen(["kubectl","-n",ns,"get",kind,"-w","-o","json","--output-watch-events"], stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
    dec, buf = json.JSONDecoder(), ""
    for line in p.stdout:
        buf += line
        if not line.rstrip("\n").endswith("}"): continue   # one event per line, or one indented object
        try: ev, _ = dec.raw_decode(buf.strip())
        except ValueError: continue
        buf = ""
        o = ev["object"]; n = o["metadata"]["name"]
        if not n.startswith(app): continue
        st = o.get("status", {})
        if kind == "pods":
            cs = (st.get("containerStatuses") or [{}])[0]
            state = next(iter(cs.get("state", {}) or {"none":0}))
            say("Pod", n, ev["type"], "node="+str(o["spec"].get("nodeName")), "phase="+str(st.get("phase")), "container="+state, "ready="+str(cs.get("ready", False)))
        else:
            say(o["kind"], n, ev["type"], "wants="+str(o["spec"].get("replicas")), "has="+str(st.get("replicas",0)), "ready="+str(st.get("readyReplicas",0)))
for k in ("deployments","replicasets","pods"): threading.Thread(target=run, args=(k,), daemon=True).start()
time.sleep(float(sys.argv[4]))
