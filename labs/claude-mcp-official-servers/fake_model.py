#!/usr/bin/env python3
"""A stand-in for the model, on this machine only. It answers Claude Code's first request with ONE tool call (read from
CALL_FILE: {"name", "input"}) and the next one with the word "done". No real model, no account, no key.
It also writes down which tools Claude Code offered (TOOLS_FILE), with the size of each definition."""
import http.server, json, os

PORT = int(os.environ.get("PORT", "8377"))
CALL_FILE, RESULT_FILE, TOOLS_FILE = (os.environ[k] for k in ("CALL_FILE", "RESULT_FILE", "TOOLS_FILE"))


def blocks(message):
    content = message.get("content")
    return content if isinstance(content, list) else []


class Handler(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *a):
        pass

    def send(self, body, ctype="application/json"):
        body = body.encode()
        self.send_response(200)
        self.send_header("content-type", ctype)
        self.send_header("content-length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_HEAD(self):
        self.send("")

    def do_GET(self):
        if self.path == "/page.html":
            return self.send("<html><body><h1>Private page</h1></body></html>", "text/html")
        self.send("{}")

    def do_POST(self):
        raw = self.rfile.read(int(self.headers.get("content-length", 0)))
        if not self.path.startswith("/v1/messages"):
            return self.send("{}")
        if "count_tokens" in self.path:
            return self.send('{"input_tokens": 10}')
        req = json.loads(raw)
        tools = req.get("tools", [])
        results = [b for m in req.get("messages", []) for b in blocks(m) if b.get("type") == "tool_result"]
        if results:
            with open(RESULT_FILE, "w") as f:
                json.dump({"is_error": results[-1].get("is_error", False), "content": results[-1].get("content")}, f)
            block, stop = {"type": "text", "text": "done"}, "end_turn"
        elif any(t.get("name") == "Bash" for t in tools):
            with open(TOOLS_FILE, "w") as f:
                json.dump({t.get("name", "?"): len(json.dumps(t)) for t in tools}, f)
            call = json.load(open(CALL_FILE))
            block, stop = {"type": "tool_use", "id": "toolu_lab_1", "name": call["name"], "input": call["input"]}, "tool_use"
        else:
            block, stop = {"type": "text", "text": "ok"}, "end_turn"
        usage = {"input_tokens": 10, "output_tokens": 10}
        msg = {"id": "msg_lab", "type": "message", "role": "assistant", "model": req.get("model", "lab"),
               "content": [], "stop_reason": None, "stop_sequence": None, "usage": usage}
        if not req.get("stream"):
            return self.send(json.dumps({**msg, "content": [block], "stop_reason": stop}))
        if block["type"] == "tool_use":
            start, delta = {**block, "input": {}}, {"type": "input_json_delta", "partial_json": json.dumps(block["input"])}
        else:
            start, delta = {"type": "text", "text": ""}, {"type": "text_delta", "text": block["text"]}
        events = [
            {"type": "message_start", "message": msg},
            {"type": "content_block_start", "index": 0, "content_block": start},
            {"type": "content_block_delta", "index": 0, "delta": delta},
            {"type": "content_block_stop", "index": 0},
            {"type": "message_delta", "delta": {"stop_reason": stop, "stop_sequence": None}, "usage": usage},
            {"type": "message_stop"},
        ]
        self.send("".join(f"event: {e['type']}\ndata: {json.dumps(e)}\n\n" for e in events), "text/event-stream")


http.server.ThreadingHTTPServer(("127.0.0.1", PORT), Handler).serve_forever()
