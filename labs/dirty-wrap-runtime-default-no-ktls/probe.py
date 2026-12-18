"""Normal calls only, no exploit: which of these can this container still make? Run with: kubectl exec -i <pod> -- python3 - < probe.py"""
import ctypes, errno, http.client, socket, struct
def name(f):
    try: return f() or "yes"
    except OSError as e: return "no " + errno.errorcode.get(e.errno, str(e.errno))
libc = ctypes.CDLL(None, use_errno=True)
srv = socket.create_server(("127.0.0.1", 0)); c = socket.create_connection(srv.getsockname())
def opt(level, option, value=1): return lambda: c.setsockopt(level, option, value)
T, S = socket.IPPROTO_TCP, socket.SOL_SOCKET
print("kernel TLS:", name(opt(T, 31, b"tls")))   # 31 = TCP_ULP
print("7 everyday socket options:", "yes" if {name(o) for o in (opt(T, socket.TCP_NODELAY), opt(T, socket.TCP_KEEPIDLE, 60), opt(T, socket.TCP_USER_TIMEOUT, 9000),
      opt(T, socket.TCP_QUICKACK), opt(S, socket.SO_KEEPALIVE), opt(S, socket.SO_RCVBUF, 65536), opt(socket.IPPROTO_IP, socket.IP_TOS, 16))} == {"yes"} else "no")
def call(number, *args):
    """Refused by the filter, or answered by the kernel? The arguments are empty, so nothing happens either way."""
    ctypes.set_errno(0); r = libc.syscall(number, *args); e = ctypes.get_errno()
    return "refused" if r < 0 and e == errno.EPERM else "reaches the kernel"
print("io_uring_setup:", call(425, 0, None))
if struct.calcsize("P") == 8:   # 64-bit numbers
    for n, nr, a in (("unshare", 272, (0,)), ("add_key", 248, (None, None, None, 0, 0)), ("keyctl", 250, (9999,)), ("userfaultfd", 323, (-1,))): print(n + ":", call(nr, *a))
def web():
    h = http.client.HTTPSConnection("registry.k8s.io", timeout=20); h.request("GET", "/")
    return "yes" if h.getresponse().status < 500 else "no"
print("HTTPS to the internet:", name(web))
