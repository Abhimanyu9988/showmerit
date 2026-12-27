"""Normal calls only, no exploit: can this container switch kernel TLS on, start io_uring, set an everyday TCP option, and reach an HTTPS site?"""
import ctypes, errno, http.client, socket, sys
def name(f):
    try: return f() or "yes"
    except OSError as e: return "no " + errno.errorcode.get(e.errno, str(e.errno))
srv = socket.create_server(("127.0.0.1", 0)); c = socket.create_connection(srv.getsockname())
print("TCP_NODELAY:", name(lambda: c.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)))
print("kernel TLS:", name(lambda: c.setsockopt(socket.IPPROTO_TCP, 31, b"tls")))   # 31 = TCP_ULP
def uring():
    libc = ctypes.CDLL(None, use_errno=True)
    if libc.syscall(425, 1, ctypes.create_string_buffer(120)) < 0: raise OSError(ctypes.get_errno(), "")   # 425 = io_uring_setup
print("io_uring:", name(uring))
def web():
    h = http.client.HTTPSConnection("registry.k8s.io", timeout=20); h.request("GET", "/")
    return "yes" if h.getresponse().status < 500 else "no"
print("HTTPS to the internet:", name(web))
