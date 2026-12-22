#!/usr/bin/env python3
"""Starts an MCP server and passes everything through unchanged, while writing both directions to a log.
mcp_tee.py LOG command args...   ("C>" is what Claude Code sent, "S>" what the server sent)"""
import subprocess, sys, threading

log = open(sys.argv[1], "ab", buffering=0)
p = subprocess.Popen(sys.argv[2:], stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE)


def pump(src, dst, mark):
    for line in iter(src.readline, b""):
        log.write(mark + line)
        dst.write(line)
        dst.flush()


def up():
    pump(sys.stdin.buffer, p.stdin, b"C> ")
    p.stdin.close()


threading.Thread(target=up, daemon=True).start()
e = threading.Thread(target=pump, args=(p.stderr, sys.stderr.buffer, b"E> "), daemon=True)
e.start()
pump(p.stdout, sys.stdout.buffer, b"S> ")
sys.exit(p.wait())
