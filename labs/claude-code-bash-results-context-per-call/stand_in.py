#!/usr/bin/env python3
"""A stand-in for the model, on this machine only: no AI, no account, no key. It plays a fixed script of tool calls
(STEPS, a JSON list of [tool, input]) and then says "done". Every request Claude Code sends is kept in REQ_DIR.
The usage it reports is made up: input_tokens is the request's size in bytes divided by 4, so a transcript shows the
context growing the way it would. It is not Anthropic's count. With REJECT=1 it behaves like a gateway that doesn't know
tool search: error 400 for every request that names it."""
import http.server, json, os

PORT, REQ_DIR = int(os.environ["PORT"]), os.environ["REQ_DIR"]
STEPS, REJECT = json.loads(os.environ.get("STEPS") or "[]"), os.environ.get("REJECT") == "1"
seen = [0]


class Handler(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *a):
        pass

    def send(self, body, ctype="application/json", code=200):
        body = body.encode()
        self.send_response(code)
        self.send_header("content-type", ctype)
        self.send_header("content-length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def do_HEAD(self):
        self.send("")

    def do_GET(self):
        self.send("{}")

    def do_POST(self):
        raw = self.rfile.read(int(self.headers.get("content-length", 0)))
        if "count_tokens" in self.path:
            return self.send(json.dumps({"input_tokens": len(raw) // 4}))
        if not self.path.startswith("/v1/messages"):
            return self.send("{}")
        seen[0] += 1
        n, req = seen[0], json.loads(raw)
        refused = REJECT and (b'"defer_loading"' in raw or b'"tool_reference"' in raw)
        with open(f"{REQ_DIR}/{n:03d}{'-refused' if refused else ''}.json", "wb") as f:
            f.write(raw)
        if refused:
            return self.send(json.dumps({"type": "error", "error": {"type": "invalid_request_error",
                             "message": "tools.0.defer_loading: Extra inputs are not permitted"}}), code=400)
        if n > 40:
            return self.send('{"type":"error","error":{"type":"invalid_request_error","message":"lab: too many requests"}}', code=400)
        done = sum(b.get("type") == "tool_result" for m in req["messages"] if isinstance(m["content"], list) for b in m["content"])
        block, stop = {"type": "text", "text": "done"}, "end_turn"
        if any(t.get("name") == "Bash" for t in req.get("tools", [])) and done < len(STEPS):
            block, stop = {"type": "tool_use", "id": f"toolu_lab_{done}", "name": STEPS[done][0], "input": STEPS[done][1]}, "tool_use"
        usage = {"input_tokens": len(raw) // 4, "output_tokens": 10}
        msg = {"id": f"msg_lab_{n}", "type": "message", "role": "assistant", "model": req.get("model", "lab"), "content": [],
               "stop_reason": None, "stop_sequence": None, "usage": usage}
        if not req.get("stream"):
            return self.send(json.dumps({**msg, "content": [block], "stop_reason": stop}))
        if block["type"] == "tool_use":
            start, delta = {**block, "input": {}}, {"type": "input_json_delta", "partial_json": json.dumps(block["input"])}
        else:
            start, delta = {"type": "text", "text": ""}, {"type": "text_delta", "text": block["text"]}
        events = [{"type": "message_start", "message": msg},
                  {"type": "content_block_start", "index": 0, "content_block": start},
                  {"type": "content_block_delta", "index": 0, "delta": delta},
                  {"type": "content_block_stop", "index": 0},
                  {"type": "message_delta", "delta": {"stop_reason": stop, "stop_sequence": None}, "usage": usage},
                  {"type": "message_stop"}]
        self.send("".join(f"event: {e['type']}\ndata: {json.dumps(e)}\n\n" for e in events), "text/event-stream")


http.server.ThreadingHTTPServer(("127.0.0.1", PORT), Handler).serve_forever()
