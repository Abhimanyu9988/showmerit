"""Small readers for the lab's saved API replies. Not part of the guide: they only summarise what Prometheus answered."""
import collections, json, sys


def load(path):
    try:
        return json.load(open(path) if path != "-" else sys.stdin)
    except Exception:
        return None


def summ(path, n):
    d = load(path)
    if d is None:
        return "NOT JSON"
    if d.get("status") != "success":
        return "status %s %s" % (d.get("status"), d.get("error"))
    r = d["data"]["result"]
    out = "%d series (%s)" % (len(r), d["data"]["resultType"])
    for s in r[:n]:
        m = s["metric"]
        v = s["value"][1] if "value" in s else "%d points" % len(s.get("values", []))
        out += " | " + ",".join("%s=%s" % (k, m[k]) for k in sorted(m)) + " = " + str(v)
    return out


def labels(path):
    r = load(path)["data"]["result"]
    return str(sorted({k for s in r for k in s["metric"]}))


def targets(path):
    parts = []
    for t in load(path)["data"]["activeTargets"]:
        l = t["labels"]
        parts.append(("%s %s group=%s %s %s" % (l.get("job"), l.get("instance"), l.get("group", "-"), t["health"], t.get("lastError", ""))).strip() + ";")
    return " ".join(parts)


def percpu(path):
    r = load(path)["data"]["result"]
    c = collections.Counter((s["metric"]["instance"], s["metric"].get("group")) for s in r)
    per = "; ".join("%s group=%s: %d series" % (i, g, n) for (i, g), n in sorted(c.items()))
    return per + " | cpus %d, modes %d" % (len({s["metric"]["cpu"] for s in r}), len({s["metric"]["mode"] for s in r}))


def example(path):
    want = {"cpu": "0", "group": "production", "instance": "localhost:8080", "job": "node", "mode": "idle"}
    r = load(path)["data"]["result"]
    return "page example series present: %s" % any({k: v for k, v in s["metric"].items() if k != "__name__"} == want for s in r)


def names(path):
    return str(len(load(path)["data"]))


def rules(path):
    out = []
    for g in load(path)["data"]["groups"]:
        for r in g["rules"]:
            out.append("%s %s health=%s %s" % (g["name"], r["name"], r["health"], r.get("lastError", "")))
    return "; ".join(out) or "no rules"


if __name__ == "__main__":
    cmd, path = sys.argv[1], sys.argv[2]
    try:
        if cmd == "summ":
            print(summ(path, int(sys.argv[3]) if len(sys.argv) > 3 else 3))
        else:
            print(globals()[cmd](path))
    except Exception as e:
        print("could not read %s: %r" % (path, e))
