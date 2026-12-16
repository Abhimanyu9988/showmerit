"""Set up showmerit.com on Resend so Join the team can email anyone, then check it is verified.

It adds the domain to Resend if it isn't there yet (EU region), adds the records Resend asks for at Porkbun (only ones
that are missing; it never changes or deletes a record), and asks Resend to verify. Safe to run on every deploy.

Usage: RESEND_API_KEY=... PORKBUN_API_KEY=... PORKBUN_SECRET_KEY=... python tools/join_resend.py
"""
import json
import os
import pathlib
import sys
import urllib.error
import urllib.request

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from dns_setup import DOMAIN, call, short_name  # noqa: E402

API = os.environ.get("RESEND_BASE", "https://api.resend.com")


def resend(method, path, body=None):
    request = urllib.request.Request(f"{API}{path}", method=method, data=json.dumps(body).encode() if body is not None else None,
                                     headers={"Authorization": f"Bearer {os.environ['RESEND_API_KEY']}",
                                              "Content-Type": "application/json", "User-Agent": "showmerit-join"})
    try:
        with urllib.request.urlopen(request, timeout=30) as response:
            return json.load(response)
    except urllib.error.HTTPError as error:
        sys.exit(f"Resend refused {method} {path}: {error.code} {error.read()[:300]!r}. Nothing further was changed.")


def wanted(records):
    """Resend's records as (short name, type, content, priority) for Porkbun. Names come relative to the domain."""
    out = []
    for r in records:
        name = r["name"].removesuffix("." + DOMAIN).removesuffix(DOMAIN).rstrip(".")
        if r["type"] not in ("MX", "TXT", "CNAME") or not name or " " in name:
            sys.exit(f"Unexpected record from Resend, nothing changed: {r}")
        content = r["value"].strip('"')
        out.append((name, r["type"], content, str(r.get("priority", "")) if r["type"] == "MX" else ""))
    return out


def main():
    domains = resend("GET", "/domains").get("data", [])
    domain = next((d for d in domains if d["name"] == DOMAIN), None)
    if domain is None:
        domain = resend("POST", "/domains", {"name": DOMAIN, "region": "eu-west-1"})
        print(f"Added {DOMAIN} to Resend")
    domain = resend("GET", f"/domains/{domain['id']}")
    print(f"Resend status: {domain['status']}")
    if domain["status"] == "verified":
        return
    have = {(short_name(r), r["type"], r["content"].strip('"').rstrip(".").lower()) for r in call(f"dns/retrieve/{DOMAIN}")["records"]}
    for name, kind, content, prio in wanted(domain.get("records", [])):
        if (name, kind, content.rstrip(".").lower()) in have:
            continue
        body = {"name": name, "type": kind, "content": content, "ttl": "600"}
        if prio:
            body["prio"] = prio
        call(f"dns/create/{DOMAIN}", body)
        print(f"Added {kind} {name}")
    resend("POST", f"/domains/{domain['id']}/verify", {})
    print("Asked Resend to verify; it checks DNS for up to 72 hours.")


if __name__ == "__main__":
    main()
