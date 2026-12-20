"""Stands in for S3. The first part of the object key says how it answers."""
import http.server, time


class H(http.server.BaseHTTPRequestHandler):
    def do_GET(self):
        code = 200
        if "/denied/" in self.path:
            code = 403
        if "/slow/" in self.path:
            time.sleep(6)
        body = b"{}" if code == 200 else b"<Error><Code>AccessDenied</Code></Error>"
        try:
            self.send_response(code)
            self.send_header("Content-Length", str(len(body)))
            self.end_headers()
            self.wfile.write(body)
        except OSError:
            pass

    def log_message(self, *a):
        pass


http.server.ThreadingHTTPServer(("0.0.0.0", 8080), H).serve_forever()
