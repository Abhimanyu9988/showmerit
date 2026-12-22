#!/usr/bin/env python3
"""A very small MCP client that can't ask anybody anything. It lists a server's tools and makes one call.
mcp_ask.py TOOL JSON command args...   prints {"tools", "answer", "is_error", "seconds"}"""
import json, subprocess, sys, time, threading

tool, args, cmd = sys.argv[1], json.loads(sys.argv[2]), sys.argv[3:]
p = subprocess.Popen(cmd, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
threading.Timer(280, p.kill).start()


def send(m):
    p.stdin.write((json.dumps({"jsonrpc": "2.0", **m}) + "\n").encode())
    p.stdin.flush()


def answer(i):
    for line in iter(p.stdout.readline, b""):
        m = json.loads(line)
        if m.get("id") == i and "method" not in m:
            return m
    print(json.dumps({"tools": [], "answer": "THE SERVER STOPPED", "is_error": True, "seconds": 0}), flush=True)
    import os; os._exit(0)


send({"id": 1, "method": "initialize", "params": {"protocolVersion": "2025-06-18", "capabilities": {}, "clientInfo": {"name": "lab", "version": "1"}}})
answer(1)
send({"method": "notifications/initialized"})
send({"id": 2, "method": "tools/list"})
tools = sorted(t["name"] for t in answer(2)["result"]["tools"])
t0 = time.time()
send({"id": 3, "method": "tools/call", "params": {"name": tool, "arguments": args}})
r = answer(3)
took = time.time() - t0
res = r.get("result", {})
text = " ".join(c.get("text", "") for c in res.get("content", [])) or json.dumps(r.get("error", res))
print(json.dumps({"tools": tools, "answer": text[:1500], "is_error": bool(res.get("isError")) or "error" in r, "seconds": round(took, 2)}), flush=True)
import os; p.kill(); os._exit(0)
