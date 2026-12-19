#!/usr/bin/env python3
"""Take the RuntimeDefault seccomp profile a node really uses and make a copy that also refuses kernel TLS.

  sudo crictl inspect <id of a container that runs with RuntimeDefault> | python3 make_profile.py > runtime-default-no-ktls.json

RuntimeDefault is a list of allowed calls, and a call that is allowed without conditions stays allowed, whatever refusal you add next to it. So
setsockopt comes off the list and goes back with a condition: allowed unless it is (level 6 = TCP, option 31 = TCP_ULP), the call that
switches kernel TLS on. seccomp can't say "not both", so there is one rule per bit that differs. Only the low 32 bits count, as in the kernel.
Also refused: setsockopt through the old 32-bit socketcall, which hides its arguments, and io_uring, which can set socket options itself."""
import copy, json, sys
MASK = "SCMP_CMP_MASKED_EQ"

def differs(index, number):
    """Conditions of which at least one is true when the low 32 bits of argument <index> are not <number>."""
    return [[{"index": index, "value": 1 << b, "valueTwo": (number ^ (1 << b)) & (1 << b), "op": MASK}] for b in range(32)]

def without(profile, names):
    for rule in profile["syscalls"]:
        rule["names"] = [n for n in rule["names"] if n not in names]
    profile["syscalls"] = [r for r in profile["syscalls"] if r["names"]]

def build(profile):
    p = copy.deepcopy(profile)
    if p["defaultAction"] not in ("SCMP_ACT_ERRNO", "SCMP_ACT_KILL", "SCMP_ACT_KILL_PROCESS"):
        sys.exit("This profile allows what it doesn't name, so it isn't a RuntimeDefault. Nothing written.")
    if any(r.get("args") and {"setsockopt", "socketcall"} & set(r["names"]) for r in p["syscalls"]):
        sys.exit("This profile already has conditions on setsockopt or socketcall. Nothing written, look at it by hand.")
    had = {n for r in p["syscalls"] if r["action"] == "SCMP_ACT_ALLOW" for n in r["names"]}
    without(p, {"setsockopt", "socketcall", "io_uring_setup", "io_uring_enter", "io_uring_register"})
    def allow(name, conditions):
        if name in had: p["syscalls"] += [{"names": [name], "action": "SCMP_ACT_ALLOW", "args": c} for c in conditions]
    allow("setsockopt", differs(1, 6) + differs(2, 31))
    allow("socketcall", differs(0, 14))
    return p

def allowed(profile, name, args):
    """What the profile answers for one call, worked out here without a kernel."""
    for r in profile["syscalls"]:
        if name in r["names"] and r["action"] == "SCMP_ACT_ALLOW" and all(args[a["index"]] & a["value"] == a["valueTwo"] for a in r.get("args", [])):
            return True
    return False

def selftest():
    p = build({"defaultAction": "SCMP_ACT_ERRNO", "syscalls": [{"names": ["read", "setsockopt", "socketcall", "io_uring_setup"], "action": "SCMP_ACT_ALLOW"}]})
    n = 0
    for high in (0, 1 << 32, 0xffffffff << 32):
        for level in range(300):
            for option in range(300):
                assert allowed(p, "setsockopt", [3, high | level, high | option, 0, 0]) == ((level, option) != (6, 31)), (high, level, option); n += 1
    assert [c for c in range(64) if not allowed(p, "socketcall", [c])] == [14] and not allowed(p, "io_uring_setup", [1, 0]) and allowed(p, "read", [0])
    print(f"ok, {n} combinations of level and option: only level 6 with option 31 is refused")

if __name__ == "__main__":
    if "--selftest" in sys.argv: selftest(); sys.exit()
    d = json.load(sys.stdin); d = d if "defaultAction" in d else ((d.get("info") or {}).get("runtimeSpec") or {}).get("linux", {}).get("seccomp")
    if not d: sys.exit("No seccomp profile in there. Is it a container with seccompProfile RuntimeDefault?")
    json.dump(build(d), sys.stdout, indent=1); print()
