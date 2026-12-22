#!/usr/bin/env python3
"""PyPI as it was before 18 December, for one package: passes PyPI's own answers and cache times on, and leaves out
mcp-server-git 2026.12.18 while the file HIDE exists. So a plain `uvx mcp-server-git` can be started "last week" and again today."""
import hashlib, http.server, json, os, urllib.error, urllib.request

HIDE, PORT = os.environ["HIDE"], int(os.environ["INDEX_PORT"])
KIND = "application/vnd.pypi.simple.v1+json"


class H(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def log_message(self, *a):
        pass

    def do_GET(self):
        try:
            r = urllib.request.urlopen(urllib.request.Request("https://pypi.org" + self.path, headers={"Accept": KIND}))
            body, code, cache = r.read(), 200, r.headers.get("cache-control", "")
        except urllib.error.HTTPError as e:
            body, code, cache = b"", e.code, ""
        if code == 200 and "/mcp-server-git/" in self.path and os.path.exists(HIDE):
            d = json.loads(body)
            d["files"] = [f for f in d["files"] if "2026.12.18" not in f["filename"]]
            d["versions"] = [v for v in d.get("versions", []) if v != "2026.12.18"]
            body = json.dumps(d).encode()
        tag = '"%s"' % hashlib.sha256(body).hexdigest()[:20]
        if code == 200 and self.headers.get("If-None-Match") == tag:
            code, body = 304, b""
        if "/mcp-server-git/" in self.path:
            open(HIDE + ".log", "a").write(f"{code} hidden={os.path.exists(HIDE)} cache-control={cache}\n")
        self.send_response(code)
        self.send_header("content-type", KIND)
        self.send_header("cache-control", cache)
        self.send_header("etag", tag)
        self.send_header("content-length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)


http.server.ThreadingHTTPServer(("127.0.0.1", PORT), H).serve_forever()
