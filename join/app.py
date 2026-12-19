"""Joinbox: a free, self-hosted "join the team" list. One AWS Lambda, one DynamoDB table, and email through Amazon SES
or, when RESEND_API_KEY is set, through Resend's HTTPS API (no SES production access needed).

Public, through the Lambda function URL:
  POST /join      {"email", "name"?, "show_name"?, "note"?, "website"?}   store a pending member, email a confirm link;
                                                                         from a confirmed member, just saves the note
                                                                         with "topic" (a slug from TOPICS): only tell them
                                                                         when that one thing is fixed, then forget them
  GET  /confirm?t=TOKEN                                                  confirm, send a welcome, redirect to THANKS_URL
  GET  /leave?t=TOKEN                                                    with LEAVE_PAGE set, send them to a page with a Leave
                                                                         button (mail scanners open links, and must not
                                                                         remove anyone); without it, leave at once
  POST /leave?t=TOKEN                                                    leave: that button, or a mail app's one-click unsubscribe
  GET  /members                                                          names of confirmed members who chose to show them

Private, only by a direct Lambda invoke with IAM permission (never through the URL):
  {"action": "send", "id": "...", "subject": "...", "text": "..."}       email every confirmed team member, once per id
  {"action": "fixed", "topic": "...", "subject": "...", "text": "..."}   email everyone waiting for that topic once, then delete
                                                                         those who asked for nothing else
  {"action": "count"}                                                    how many members are confirmed and pending
  {"action": "notes"}                                                    what people told the team when joining or after

Nothing here reveals whether an address is on the list: /join answers the same way for new, pending and confirmed.
"""
import base64
import binascii
import hmac
import json
import os
import re
import secrets
import time
import urllib.parse
import urllib.request

EMAIL = re.compile(r"[A-Za-z0-9._%+'-]{1,64}@[A-Za-z0-9.-]{1,190}\.[A-Za-z]{2,24}")
DAY = 24 * 3600
OK = "Check your inbox and tap the link to confirm."

_table = None
_ses = None


def table():
    global _table
    if _table is None:
        import boto3
        _table = boto3.resource("dynamodb").Table(os.environ["TABLE"])
    return _table


def ses():
    global _ses
    if _ses is None:
        import boto3
        _ses = boto3.client("sesv2")
    return _ses


def env(name, default=""):
    return os.environ.get(name, default)


# ---------- small helpers ----------

def clean(text, limit):
    """Plain text only: no control characters, no angle brackets, trimmed to a limit."""
    text = re.sub(r"[\x00-\x1f\x7f<>]", " ", str(text or ""))
    return re.sub(r"\s+", " ", text).strip()[:limit]


def make_token(email):
    tag = base64.urlsafe_b64encode(email.encode()).decode().rstrip("=")
    return f"{tag}.{secrets.token_urlsafe(24)}"


def email_from_token(token):
    try:
        tag = token.split(".", 1)[0]
        return base64.urlsafe_b64decode(tag + "=" * (-len(tag) % 4)).decode()
    except (ValueError, UnicodeDecodeError, binascii.Error):
        return ""


def member_for(token):
    """The member a link belongs to, or None. The token must match the one saved for that address."""
    email = email_from_token(token or "")
    if not EMAIL.fullmatch(email):
        return None
    item = table().get_item(Key={"pk": f"m#{email.lower()}"}).get("Item")
    if item and hmac.compare_digest(str(item.get("token", "")), token):
        return item
    return None


def reply(status, body=None, headers=None):
    return {"statusCode": status, "headers": {"Content-Type": "application/json", **(headers or {})},
            "body": json.dumps(body or {})}


def redirect(url):
    return {"statusCode": 303, "headers": {"Location": url}, "body": ""}


def link(base, path, token):
    return f"{base}{path}?t={urllib.parse.quote(token)}"


_topics = {"at": 0, "found": None}


def topics_on():
    """The fixes people can wait for now. Anything else is refused. TOPICS_URL is a JSON list of slugs on the site, so a new
    one works as soon as the site shows it; it's kept for five minutes. If it can't be read: the last list, else TOPICS."""
    if env("TOPICS_URL") and time.time() - _topics["at"] > 300:
        try:
            with urllib.request.urlopen(env("TOPICS_URL"), timeout=4) as response:
                _topics.update(at=time.time(), found={str(t) for t in json.load(response)})
        except (OSError, ValueError, TypeError) as error:
            print(f"topics: couldn't read the list ({type(error).__name__})")
    found = _topics["found"] if env("TOPICS_URL") and _topics["found"] is not None else re.split(r"[,\s]+", env("TOPICS"))
    return {t for t in found if re.fullmatch(r"[a-z0-9-]{1,60}", t)}


def on_team(item):
    """True for people who joined the team, False for those who only wait for a fix (they get nothing else)."""
    return not item.get("fix_only")


def mail(to, subject, text, leave_url):
    """One plain-text email, with a one-click unsubscribe header so mail apps show an Unsubscribe button."""
    body = f"{text}\n\n--\nLeave anytime: {leave_url}\n"
    headers = {"List-Unsubscribe": f"<{leave_url}>", "List-Unsubscribe-Post": "List-Unsubscribe=One-Click"}
    if env("RESEND_API_KEY"):
        return resend_send({"from": env("FROM"), "to": [to], "subject": subject, "text": body, "headers": headers})
    ses().send_email(
        FromEmailAddress=env("FROM"),
        Destination={"ToAddresses": [to]},
        Content={"Simple": {
            "Subject": {"Data": subject, "Charset": "UTF-8"},
            "Body": {"Text": {"Data": body, "Charset": "UTF-8"}},
            "Headers": [{"Name": k, "Value": v} for k, v in headers.items()]}})


def resend_send(payload):
    """Send one email through Resend (https://resend.com/docs/api-reference/emails/send-email). Raises on failure."""
    request = urllib.request.Request("https://api.resend.com/emails", data=json.dumps(payload).encode(), method="POST",
                                     headers={"Authorization": f"Bearer {env('RESEND_API_KEY')}",
                                              "Content-Type": "application/json", "User-Agent": "joinbox"})
    with urllib.request.urlopen(request, timeout=20) as response:
        return json.load(response)


def under_hourly_cap():
    """Count confirm emails per hour. Stops a flood of fake sign-ups from making us email strangers."""
    hour = time.strftime("%Y%m%d%H", time.gmtime())
    found = table().update_item(Key={"pk": f"rate#{hour}"}, UpdateExpression="ADD sent :one SET expires = :exp",
                                ExpressionAttributeValues={":one": 1, ":exp": int(time.time()) + 2 * DAY},
                                ReturnValues="UPDATED_NEW")
    return int(found["Attributes"]["sent"]) <= int(env("MAX_PER_HOUR", "60"))


# ---------- public routes ----------

def join(body, base):
    if clean(body.get("website"), 10):            # a hidden field people never see; bots fill it in
        return reply(200, {"ok": True, "message": OK})
    email = clean(body.get("email"), 254).lower()
    if not EMAIL.fullmatch(email):
        return reply(400, {"ok": False, "message": "That email doesn't look right."})
    topic = str(body.get("topic") or "")
    if topic and topic not in topics_on():
        return reply(400, {"ok": False, "message": "That one is already fixed, or we aren't watching it."})
    key = {"pk": f"m#{email}"}
    item = table().get_item(Key=key).get("Item")
    now = int(time.time())
    confirmed = bool(item and item.get("status") == "confirmed")
    if confirmed and topic:                            # they proved the address is theirs, so only add the topic
        if topic not in item.get("topics", []):
            table().put_item(Item={**item, "topics": sorted({*item.get("topics", []), topic})})
        return reply(200, {"ok": True, "message": OK})
    if confirmed and on_team(item):
        note = clean(body.get("note"), 500)
        if note:                                       # a member can come back anytime and tell the team something
            table().put_item(Item={"pk": f"note#{now}#{secrets.token_hex(4)}", "email": email, "note": note, "at": now})
            return reply(200, {"ok": True, "message": "Thanks, the team will read it."})
        return reply(200, {"ok": True, "message": OK})
    if item and now - int(item.get("last_mail", 0)) < DAY:   # one confirm email a day per address
        if topic and topic not in item.get("topics", []):     # a second bug before confirming: the link they have covers both
            table().put_item(Item={**item, "topics": sorted({*item.get("topics", []), topic})})
        return reply(200, {"ok": True, "message": OK})
    if not under_hourly_cap():
        return reply(429, {"ok": False, "message": "Lots of people are joining right now. Please try again in an hour."})
    if confirmed:                                      # waits for a fix and now wants to join: ask by email first
        table().put_item(Item={**item, "wants_team": True, "last_mail": now, "name": clean(body.get("name"), 60),
                               "show_name": body.get("show_name") is True, "note": clean(body.get("note"), 500)})
        token = item["token"]
    else:
        token = make_token(email)
        old = item or {}
        table().put_item(Item={**key, "email": email, "status": "pending", "token": token, "last_mail": now,
                               "created": old.get("created", now), "name": clean(body.get("name"), 60),
                               "show_name": body.get("show_name") is True, "note": clean(body.get("note"), 500),
                               "topics": sorted({*old.get("topics", []), *([topic] if topic else [])}),
                               "fix_only": bool(topic),          # the email they confirm says which of the two it is
                               "expires": now + 7 * DAY})              # unconfirmed sign-ups clean themselves up
    site = env("SITE_NAME", "the team")
    if topic:
        mail(email, f"Confirm: tell me when it's fixed ({site})",
             f"Tap to confirm. We'll email you once, when the fix is out:\n{link(base, '/confirm', token)}\n\n"
             "If this wasn't you, ignore this email and nothing happens.", link(base, "/leave", token))
        return reply(200, {"ok": True, "message": OK})
    mail(email, f"Confirm you're joining {site}",
         f"Tap to confirm and join {site}:\n{link(base, '/confirm', token)}\n\n"
         "If this wasn't you, ignore this email and nothing happens.", link(base, "/leave", token))
    return reply(200, {"ok": True, "message": OK})


def confirm(token, base):
    item = member_for(token)
    if not item:
        return redirect(env("ERROR_URL", env("THANKS_URL")))
    if item.get("status") != "confirmed" or item.get("wants_team"):
        joining = bool(item.get("wants_team")) or on_team(item)
        keep = {k: v for k, v in item.items() if k not in ("expires", "wants_team")}
        table().put_item(Item={**keep, "status": "confirmed", "confirmed": int(time.time()), "fix_only": not joining})
        if not joining:
            return redirect(env("FIX_URL", env("THANKS_URL")))
        if env("WELCOME"):
            mail(item["email"], f"Welcome to {env('SITE_NAME', 'the team')}", env("WELCOME"), link(base, "/leave", token))
    return redirect(env("THANKS_URL"))


def leave(token, method):
    if method == "GET" and env("LEAVE_PAGE"):
        return redirect(env("LEAVE_PAGE") + urllib.parse.quote(token or ""))
    item = member_for(token)
    if item:
        table().delete_item(Key={"pk": item["pk"]})
    if method == "POST":
        return reply(200, {"ok": True, "message": "You've left the team. You're welcome back anytime."})
    return redirect(env("LEFT_URL", env("THANKS_URL")))


def confirmed_members():
    """Every confirmed member. A scan is fine at this size and costs fractions of a cent."""
    found, start = [], None
    while True:
        page = table().scan(**({"ExclusiveStartKey": start} if start else {}))
        found += [i for i in page.get("Items", []) if str(i.get("pk", "")).startswith("m#") and i.get("status") == "confirmed"]
        start = page.get("LastEvaluatedKey")
        if not start:
            return found


def members():
    names = sorted({i["name"] for i in confirmed_members() if on_team(i) and i.get("show_name") and i.get("name")}, key=str.lower)
    return reply(200, {"names": names}, {"Cache-Control": "public, max-age=300"})


# ---------- private actions ----------

def send(event, base):
    """Email every confirmed team member. The same id never goes out twice, so a retried job can't double-send."""
    ident, subject, text = clean(event.get("id"), 120), clean(event.get("subject"), 150), str(event.get("text") or "")[:5000]
    if not (ident and subject and text.strip()):
        return {"ok": False, "error": "id, subject and text are required"}
    try:
        table().put_item(Item={"pk": f"sent#{ident}", "at": int(time.time())}, ConditionExpression="attribute_not_exists(pk)")
    except Exception as error:   # the boto3 ConditionalCheckFailedException, without importing botocore here
        if "ConditionalCheckFailed" in type(error).__name__ or "ConditionalCheckFailed" in str(error):
            return {"ok": True, "sent": 0, "note": "already sent"}
        raise
    sent = 0
    for item in filter(on_team, confirmed_members()):
        mail(item["email"], subject, text, link(base, "/leave", item["token"]))
        sent += 1
        time.sleep(0.1)              # stays under Amazon SES's default sending rate
    return {"ok": True, "sent": sent}


def fixed(event, base):
    """Tell everyone waiting for one topic, once each. The topic comes off a person right after their email, and someone who
    asked for nothing else is deleted, so a retry only reaches those the last run missed."""
    topic, subject, text = str(event.get("topic") or ""), clean(event.get("subject"), 150), str(event.get("text") or "")[:5000]
    if not (re.fullmatch(r"[a-z0-9-]{1,60}", topic) and subject and text.strip()):
        return {"ok": False, "error": "topic, subject and text are required"}
    sent = failed = 0
    for item in confirmed_members():
        if topic not in item.get("topics", []):
            continue
        left = [t for t in item["topics"] if t != topic]
        done = not left and not on_team(item) and not item.get("wants_team")
        try:
            mail(item["email"], subject, text, link(base, "/leave", item["token"]))
        except Exception:             # one bad address must not stop the rest; the next run tries it again
            failed += 1
            continue
        if done:
            table().delete_item(Key={"pk": item["pk"]})
        else:
            table().put_item(Item={**item, "topics": left})
        sent += 1
        time.sleep(0.1)
    return {"ok": not failed, "sent": sent, "failed": failed, **({"error": f"{failed} not sent"} if failed else {})}


def notes():
    """What members and people joining told the team, newest first, for the team to read."""
    found, start = [], None
    while True:
        page = table().scan(**({"ExclusiveStartKey": start} if start else {}))
        for i in page.get("Items", []):
            pk = str(i.get("pk", ""))
            if pk.startswith("note#"):
                found.append({"at": int(i["at"]), "email": i["email"], "note": i["note"]})
            elif pk.startswith("m#") and i.get("note"):
                found.append({"at": int(i.get("created", 0)), "email": i["email"], "note": i["note"]})
        start = page.get("LastEvaluatedKey")
        if not start:
            return {"notes": sorted(found, key=lambda n: n["at"], reverse=True)}


def count():
    found, start, pending, waiting = 0, None, 0, 0
    while True:
        page = table().scan(**({"ExclusiveStartKey": start} if start else {}))
        for i in page.get("Items", []):
            if str(i.get("pk", "")).startswith("m#"):
                found += i.get("status") == "confirmed" and on_team(i)
                waiting += i.get("status") == "confirmed" and bool(i.get("topics"))
                pending += i.get("status") == "pending"
        start = page.get("LastEvaluatedKey")
        if not start:
            return {"confirmed": found, "pending": pending, "waiting_for_a_fix": waiting}


# ---------- entry point ----------

def handler(event, context=None):
    http = (event.get("requestContext") or {}).get("http")
    base = env("BASE_URL").rstrip("/")
    if not http:                                       # a direct invoke: only callers with IAM permission get here
        base = base or str(event.get("base") or "").rstrip("/")   # the function URL, which the caller knows
        if event.get("action") in ("send", "fixed"):
            if not base.startswith("https://"):
                return {"ok": False, "error": "base (the function URL) is required for leave links"}
            return send(event, base) if event["action"] == "send" else fixed(event, base)
        if event.get("action") == "count":
            return count()
        if event.get("action") == "notes":
            return notes()
        return {"ok": False, "error": "unknown action"}
    base = base or f"https://{event['requestContext']['domainName']}"
    method, path = http.get("method", "GET"), http.get("path", "/").rstrip("/") or "/"
    query = event.get("queryStringParameters") or {}
    if method == "POST" and path == "/join":
        raw = event.get("body") or "{}"
        if event.get("isBase64Encoded"):
            raw = base64.b64decode(raw).decode("utf-8", "replace")
        if len(raw) > 4000:
            return reply(413, {"ok": False, "message": "Too long."})
        try:
            body = json.loads(raw)
        except ValueError:
            return reply(400, {"ok": False, "message": "Bad request."})
        return join(body if isinstance(body, dict) else {}, base)
    if method == "GET" and path == "/confirm":
        return confirm(query.get("t", ""), base)
    if method in ("GET", "POST") and path == "/leave":
        return leave(query.get("t", ""), method)
    if method == "GET" and path == "/members":
        return members()
    return reply(404, {"ok": False, "message": "Not found."})
