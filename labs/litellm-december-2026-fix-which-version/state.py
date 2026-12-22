"""fixed or affected, from the ranges in LiteLLM's advisory GHSA-6g5v-v6mm-qqfv (18 Dec 2026)."""
import re, sys


def state(v):
    m = re.match(r"^(\d+)\.(\d+)\.(\d+)$", v or "")
    if not m:
        return "-"
    t = tuple(map(int, m.groups()))
    if t < (1, 108, 33) or (1, 109, 0) <= t <= (1, 112, 8) or (1, 113, 0) <= t <= (1, 113, 6) or t == (1, 114, 0):
        return "affected"
    return "fixed"


if __name__ == "__main__":
    print(state(sys.argv[1]))
