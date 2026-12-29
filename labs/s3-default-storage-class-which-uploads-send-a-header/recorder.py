#!/usr/bin/env python3
"""A tiny local stand-in for S3. It keeps only names and sizes: it answers just enough for an upload to finish, and writes one line per
write request with the x-amz-storage-class header the tool sent ("-" when there was none). Not S3, and it checks no signature."""
import hashlib, http.server, os, socketserver, sys, urllib.parse as u
LOG = sys.argv[2]
HAVE = {}    # object path -> (size, etag, metadata headers), so a tool that reads its upload back finds it. The bytes are not kept.
PARTS = {}
class H(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"
    def log_message(self, *a): pass
    def body(self):
        raw = self.raw()
        if "aws-chunked" not in self.headers.get("Content-Encoding", "") and "STREAMING" not in self.headers.get("x-amz-content-sha256", ""): return raw
        out, i = b"", 0      # the AWS chunk format: size;signature, data, and so on, with a checksum after the last one
        while True:
            j = raw.index(b"\r\n", i); n = int(raw[i:j].split(b";")[0], 16)
            if n == 0: return out
            out += raw[j + 2:j + 2 + n]; i = j + 2 + n + 2
    def raw(self):
        if self.headers.get("Expect", "").lower() == "100-continue": pass   # http.server already answered 100
        if "chunked" in self.headers.get("Transfer-Encoding", "").lower():
            out = b""
            while True:
                n = int(self.rfile.readline().split(b";")[0], 16)
                if n == 0:
                    while self.rfile.readline().strip(): pass
                    return out
                out += self.rfile.read(n); self.rfile.readline()
        return self.rfile.read(int(self.headers.get("Content-Length") or 0))
    def send(self, code, xml="", **h):
        b = xml.encode(); self.send_response(code)
        for k, v in h.items(): self.send_header(k.replace("_", "-"), v)
        self.send_header("Content-Type", "application/xml"); self.send_header("Content-Length", str(len(b))); self.end_headers()
        if self.command != "HEAD": self.wfile.write(b)
    def note(self, op):
        with open(LOG, "a") as f: f.write(f"{op}\t{self.headers.get('x-amz-storage-class', '-')}\t{self.headers.get('User-Agent', '-')[:90]}\n")
    def do_PUT(self):
        q = u.parse_qs(u.urlparse(self.path).query, keep_blank_values=True); b = self.body(); tag = f'"{hashlib.md5(b).hexdigest()}"'
        path = u.urlparse(self.path).path; meta = {k: v for k, v in self.headers.items() if k.lower().startswith("x-amz-meta-")}
        if "partNumber" in q:
            PARTS.setdefault(path, {})[int(q["partNumber"][0])] = (len(b), hashlib.md5(b).digest())
            if "x-amz-copy-source" in self.headers: return self.send(200, f"<CopyPartResult><ETag>{tag}</ETag><LastModified>2026-01-01T00:00:00Z</LastModified></CopyPartResult>")
            return self.send(200, ETag=tag)
        if len([p for p in u.urlparse(self.path).path.split("/") if p]) < 2 or set(q) - {"x-id"}: return self.send(200)   # bucket calls and object settings
        if "x-amz-copy-source" in self.headers:
            HAVE[path] = (11, tag, meta); self.note("CopyObject"); return self.send(200, f"<CopyObjectResult><ETag>{tag}</ETag><LastModified>2026-01-01T00:00:00Z</LastModified></CopyObjectResult>")
        HAVE[path] = (len(b), tag, meta)
        self.note("PutObject"); self.send(200, ETag=tag)
    def do_POST(self):
        p = u.urlparse(self.path); q = u.parse_qs(p.query, keep_blank_values=True); self.body(); parts = p.path.strip("/").split("/", 1)
        if "uploads" in q:
            self.note("CreateMultipartUpload"); PARTS[p.path] = {}
            HAVE[p.path] = (0, '"0-1"', {k: v for k, v in self.headers.items() if k.lower().startswith("x-amz-meta-")})
            return self.send(200, f"<InitiateMultipartUploadResult><Bucket>{parts[0]}</Bucket><Key>{parts[-1]}</Key><UploadId>lab</UploadId></InitiateMultipartUploadResult>")
        done = PARTS.pop(p.path, {}); tag = f'"{hashlib.md5(b"".join(done[n][1] for n in sorted(done))).hexdigest()}-{len(done)}"'
        HAVE[p.path] = (sum(v[0] for v in done.values()), tag, HAVE.get(p.path, (0, "", {}))[2])
        self.send(200, f'<CompleteMultipartUploadResult><Location>x</Location><Bucket>{parts[0]}</Bucket><Key>{parts[-1]}</Key><ETag>{tag}</ETag></CompleteMultipartUploadResult>')
    def do_HEAD(self):
        size = os.environ.get("SRC_SIZE", "11")
        if "/src/" in self.path:
            self.send_response(200); self.send_header("Content-Length", str(200 * 2**20) if "big" in self.path else size); self.send_header("ETag", '"0"')
            self.send_header("Last-Modified", "Thu, 01 Jan 2026 00:00:00 GMT"); self.end_headers(); return
        o = HAVE.get(u.urlparse(self.path).path)
        if o:
            self.send_response(200); self.send_header("Content-Length", str(o[0])); self.send_header("ETag", o[1])
            self.send_header("Last-Modified", "Thu, 01 Jan 2026 00:00:00 GMT")
            for k, v in o[2].items(): self.send_header(k, v)
            self.end_headers(); return
        self.send(404 if len([p for p in u.urlparse(self.path).path.split("/") if p]) > 1 else 200)
    def do_GET(self):
        q = u.parse_qs(u.urlparse(self.path).query, keep_blank_values=True)
        if "location" in q: return self.send(200, '<LocationConstraint xmlns="http://s3.amazonaws.com/doc/2006-03-01/">eu-central-1</LocationConstraint>')
        self.send(200, '<ListBucketResult xmlns="http://s3.amazonaws.com/doc/2006-03-01/"><Name>lab</Name><KeyCount>0</KeyCount><MaxKeys>1000</MaxKeys><IsTruncated>false</IsTruncated></ListBucketResult>')
    def do_DELETE(self): self.send(204)
class S(socketserver.ThreadingMixIn, http.server.HTTPServer): daemon_threads = True
s = S(("127.0.0.1", int(sys.argv[1])), H)
if len(sys.argv) > 3:    # a certificate and key: the same recorder over TLS, for tools that need it
    import ssl; c = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER); c.load_cert_chain(sys.argv[3], sys.argv[4]); s.socket = c.wrap_socket(s.socket, server_side=True)
s.serve_forever()
