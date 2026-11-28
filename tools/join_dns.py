"""Add the email-signing records Join the team needs at Porkbun: SES's three DKIM CNAMEs and, if none exists, a DMARC
record that only reports (p=none). It never changes or deletes a record, so the site and any mail setup stay as they are.

Usage: python tools/join_dns.py dkim.json, where dkim.json is the join Terraform's dkim_records output.
"""
import json
import pathlib
import re
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
from dns_setup import DOMAIN, call, short_name  # noqa: E402

TOKEN = re.compile(r"[a-z0-9]{20,64}\._domainkey\." + re.escape(DOMAIN))


def wanted(dkim):
    out = []
    for r in dkim:
        if not (TOKEN.fullmatch(r["name"]) and r["type"] == "CNAME" and r["value"] == r["name"].split(".")[0] + ".dkim.amazonses.com"):
            sys.exit(f"Unexpected DKIM record from Terraform, nothing changed: {r}")
        out.append((r["name"].removesuffix("." + DOMAIN), "CNAME", r["value"]))
    return out


def main():
    dkim = json.loads(pathlib.Path(sys.argv[1]).read_text())
    records = call(f"dns/retrieve/{DOMAIN}")["records"]
    have = {(short_name(r), r["type"], r["content"].rstrip(".").lower()) for r in records}
    names = {short_name(r) for r in records}
    for name, kind, content in wanted(dkim):
        if (name, kind, content) in have:
            continue
        if name in names:
            sys.exit(f"{name} already exists with other content. Nothing changed; fix it by hand.")
        call(f"dns/create/{DOMAIN}", {"name": name, "type": kind, "content": content, "ttl": "600"})
        print(f"Added CNAME {name}")
    if "_dmarc" not in names:
        call(f"dns/create/{DOMAIN}", {"name": "_dmarc", "type": "TXT", "content": "v=DMARC1; p=none", "ttl": "600"})
        print("Added DMARC (report only)")
    print("Email signing records are in place.")


if __name__ == "__main__":
    main()
