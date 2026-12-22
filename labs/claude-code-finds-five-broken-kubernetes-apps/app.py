import http.server, os, sys, time
what = sys.argv[1]
if what == "api":
    if not os.environ.get("DATABASE_URL"): sys.exit("FATAL: DATABASE_URL is not set")
if what == "worker":
    print("loading price list", flush=True); keep = bytearray(os.urandom(1 << 20)) * 60; print("ready", flush=True); time.sleep(1e9)
class H(http.server.BaseHTTPRequestHandler):
    def do_GET(s): s.send_response(200); s.end_headers(); s.wfile.write(b"ok " + what.encode())
    def log_message(s, *a): pass
print("listening on 8080", flush=True); http.server.ThreadingHTTPServer(("", 8080), H).serve_forever()
