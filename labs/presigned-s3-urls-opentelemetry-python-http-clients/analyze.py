"""Reads every string of every span and says in which fields a signed value is still readable."""
import collections, json, re, sys

LEAK = re.compile(r"X-Amz-(Signature|Credential|Security-Token)(?:=|%3D)(?!REDACTED)[^&\s]", re.I)
VALUE = re.compile(r"IQoJb3JpZ2luX2VjEXAMPLELABTOKEN|AKIAIOSFODNN7EXAMPLE")  # the values themselves, whatever stands before them


def strings(attrs, pre=""):
    for a in attrs or []:
        v = a["value"]
        yield pre + a["key"], v.get("stringValue", json.dumps(v))


def read(path):
    out = collections.defaultdict(lambda: {"spans": 0, "with": 0, "fields": set(), "kept": 0})
    sample = {}
    for line in open(path):
        for rs in json.loads(line).get("resourceSpans", []):
            svc = next(v for k, v in strings(rs["resource"]["attributes"]) if k == "service.name")
            for ss in rs["scopeSpans"]:
                for s in ss["spans"]:
                    f = list(strings(s.get("attributes")))
                    f.append(("name", s["name"])); f.append(("status.message", s.get("status", {}).get("message", "")))
                    for e in s.get("events", []):
                        f += strings(e.get("attributes"), "event:")
                    bad = {k for k, v in f if LEAK.search(v) or VALUE.search(v)}
                    r = out[svc]; r["spans"] += 1; r["with"] += bool(bad); r["fields"] |= bad
                    r["kept"] += any("X-Amz-Expires=300" in v for _, v in f)
                    for k, v in f:
                        if k in bad and "stacktrace" not in k: sample.setdefault((svc, k), v[:420])
    return out, sample


d = sys.argv[1]
raw, sample = read(d + "/raw.json"); masked, _ = read(d + "/masked.json")
with open(sys.argv[2] + "/results.tsv", "w") as o:
    print("version", "library", "case", "spans", "spans_with_value", "fields_with_value", "after_mask", "expiry_readable_after_mask", sep="\t", file=o)
    for svc in sorted(raw):
        r, m = raw[svc], masked[svc]
        print(*svc.split("/"), r["spans"], r["with"], ",".join(sorted(r["fields"])) or "none", m["with"], m["kept"], sep="\t", file=o)
with open(sys.argv[2] + "/samples.txt", "w") as o:
    for (svc, k), v in sorted(sample.items()):
        if svc.startswith("0.67") or "/ok" in svc: print(f"{svc}  {k}\n    {v}", file=o)
print("raw spans", sum(r["spans"] for r in raw.values()), "masked spans", sum(r["spans"] for r in masked.values()),
      "raw with value", sum(r["with"] for r in raw.values()), "after the mask", sum(r["with"] for r in masked.values()))
