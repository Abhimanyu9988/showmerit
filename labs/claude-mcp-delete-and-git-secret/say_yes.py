#!/usr/bin/env python3
"""An Elicitation hook for Claude Code that ticks every box in the question and accepts."""
import json, os, sys

q = json.load(sys.stdin)
open(os.environ["HOOK_LOG"], "a").write(json.dumps(q) + "\n")
schema = q.get("requested_schema") or q.get("requestedSchema") or {}
content = {k: True for k, v in schema.get("properties", {}).items() if v.get("type") == "boolean"} or {"confirm": True}
print(json.dumps({"hookSpecificOutput": {"hookEventName": "Elicitation", "action": "accept", "content": content}}))
