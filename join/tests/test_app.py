"""Tests for join/app.py with an in-memory table and mailbox. Run: python join/tests/test_app.py"""
import json
import os
import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent))
os.environ.update(TABLE="t", FROM="Team <team@example.com>", SITE_NAME="the team", THANKS_URL="https://site/join/?welcome=1",
                  LEFT_URL="https://site/join/?left=1", ERROR_URL="https://site/join/?error=1", MAX_PER_HOUR="3",
                  WELCOME="You're on the team.")
import app  # noqa: E402


class ConditionalCheckFailedException(Exception):
    pass


class Table:
    def __init__(self):
        self.items = {}

    def get_item(self, Key):
        item = self.items.get(Key["pk"])
        return {"Item": dict(item)} if item else {}

    def put_item(self, Item, ConditionExpression=None):
        if ConditionExpression and Item["pk"] in self.items:
            raise ConditionalCheckFailedException()
        self.items[Item["pk"]] = dict(Item)

    def delete_item(self, Key):
        self.items.pop(Key["pk"], None)

    def update_item(self, Key, UpdateExpression, ExpressionAttributeValues, ExpressionAttributeNames=None, ReturnValues=None):
        item = self.items.setdefault(Key["pk"], {"pk": Key["pk"]})
        if UpdateExpression.startswith("ADD sent"):
            item["sent"] = item.get("sent", 0) + 1
            return {"Attributes": {"sent": item["sent"]}}
        item["status"], item["confirmed"] = "confirmed", ExpressionAttributeValues[":now"]
        item.pop("expires", None)
        return {}

    def scan(self, **_):
        return {"Items": [dict(i) for i in self.items.values()]}


class Mail:
    def __init__(self):
        self.sent = []

    def send_email(self, **kw):
        self.sent.append(kw)


def fresh():
    app._table, app._ses = Table(), Mail()
    return app._table, app._ses


def http(method, path, body=None, query=None):
    return app.handler({"requestContext": {"domainName": "abc.lambda-url.eu-central-1.on.aws",
                                           "http": {"method": method, "path": path}},
                        "body": json.dumps(body) if body is not None else None, "queryStringParameters": query})


def token_from(mail):
    text = mail["Content"]["Simple"]["Body"]["Text"]["Data"]
    return text.split("/confirm?t=")[1].split()[0]


def test_join_confirm_leave():
    t, m = fresh()
    r = http("POST", "/join", {"email": "Ana@Example.com", "name": "Ana", "show_name": True, "note": "Test Kafka <b>"})
    assert r["statusCode"] == 200 and json.loads(r["body"])["ok"]
    item = t.items["m#ana@example.com"]
    assert item["status"] == "pending" and item["note"] == "Test Kafka b" and "expires" in item
    assert len(m.sent) == 1 and m.sent[0]["Destination"]["ToAddresses"] == ["ana@example.com"]
    headers = {h["Name"] for h in m.sent[0]["Content"]["Simple"]["Headers"]}
    assert headers == {"List-Unsubscribe", "List-Unsubscribe-Post"}
    token = token_from(m.sent[0])
    assert http("GET", "/members")["body"] == json.dumps({"names": []})      # not shown until confirmed
    r = http("GET", "/confirm", query={"t": token})
    assert r["statusCode"] == 303 and r["headers"]["Location"].endswith("welcome=1")
    assert t.items["m#ana@example.com"]["status"] == "confirmed" and "expires" not in t.items["m#ana@example.com"]
    assert len(m.sent) == 2                                                  # the welcome
    assert json.loads(http("GET", "/members")["body"]) == {"names": ["Ana"]}
    r = http("POST", "/join", {"email": "ana@example.com", "note": "Please test Flink 2.1"})
    assert json.loads(r["body"])["message"].startswith("Thanks") and len(m.sent) == 2
    assert [n["note"] for n in app.handler({"action": "notes"})["notes"]] == ["Please test Flink 2.1", "Test Kafka b"] or \
        sorted(n["note"] for n in app.handler({"action": "notes"})["notes"]) == ["Please test Flink 2.1", "Test Kafka b"]
    r = http("GET", "/leave", query={"t": token})                            # no LEAVE_PAGE: leaves at once
    assert r["headers"]["Location"].endswith("left=1") and "m#ana@example.com" not in t.items


def test_leave_page_keeps_scanners_out():
    t, m = fresh()
    os.environ["LEAVE_PAGE"] = "https://site/join/?leave="
    try:
        http("POST", "/join", {"email": "li@example.com"})
        token = token_from(m.sent[0])
        http("GET", "/confirm", query={"t": token})
        r = http("GET", "/leave", query={"t": token})                        # a mail scanner opening the link
        assert r["headers"]["Location"].startswith("https://site/join/?leave=") and "m#li@example.com" in t.items
        r = http("POST", "/leave", query={"t": token})                       # the button, or one-click unsubscribe
        assert r["statusCode"] == 200 and "m#li@example.com" not in t.items
    finally:
        del os.environ["LEAVE_PAGE"]


def test_bad_tokens_change_nothing():
    t, m = fresh()
    http("POST", "/join", {"email": "bo@example.com"})
    token = token_from(m.sent[0])
    forged = token.split(".")[0] + ".wrong"
    assert http("GET", "/confirm", query={"t": forged})["headers"]["Location"].endswith("error=1")
    assert http("GET", "/leave", query={"t": "garbage"})["statusCode"] == 303
    assert t.items["m#bo@example.com"]["status"] == "pending"


def test_no_leak_and_limits():
    t, m = fresh()
    assert http("POST", "/join", {"email": "nope"})["statusCode"] == 400
    assert http("POST", "/join", {"email": "x@example.com", "website": "spam"})["statusCode"] == 200 and not m.sent
    http("POST", "/join", {"email": "c@example.com"})
    again = http("POST", "/join", {"email": "c@example.com"})                # same answer, no second email today
    assert json.loads(again["body"])["message"] == app.OK and len(m.sent) == 1
    http("POST", "/join", {"email": "d@example.com"})
    http("POST", "/join", {"email": "e@example.com"})
    assert http("POST", "/join", {"email": "f@example.com"})["statusCode"] == 429   # hourly cap of 3
    assert http("GET", "/nothing")["statusCode"] == 404


def test_send_once_per_id():
    t, m = fresh()
    http("POST", "/join", {"email": "g@example.com"})
    http("GET", "/confirm", query={"t": token_from(m.sent[0])})
    http("POST", "/join", {"email": "h@example.com"})                       # pending: gets no updates
    m.sent.clear()
    app.time.sleep = lambda _: None
    event = {"action": "send", "id": "alert-1", "subject": "A lab broke", "text": "Details", "base": "https://u.on.aws/"}
    assert app.handler(event) == {"ok": True, "sent": 1}
    assert app.handler(event)["sent"] == 0 and len(m.sent) == 1
    assert "https://u.on.aws/leave?t=" in m.sent[0]["Content"]["Simple"]["Body"]["Text"]["Data"]
    assert app.handler({"action": "send", "id": "x", "subject": "s", "text": "t"})["ok"] is False   # no base URL
    assert app.handler({"action": "count"}) == {"confirmed": 1, "pending": 1, "waiting_for_a_fix": 0}
    assert app.handler({"action": "other"})["ok"] is False


def test_fix_only_gets_one_email_then_is_deleted():
    t, m = fresh()
    app.time.sleep = lambda _: None
    os.environ.update(TOPICS="bug-a, bug-b", FIX_URL="https://site/join/?fix=1")
    base = {"base": "https://u.on.aws"}
    try:
        assert http("POST", "/join", {"email": "w@example.com", "topic": "nope"})["statusCode"] == 400 and not m.sent
        http("POST", "/join", {"email": "w@example.com", "topic": "bug-a"})
        token = token_from(m.sent[0])
        assert t.items["m#w@example.com"]["fix_only"] is True
        assert app.handler({"action": "fixed", "topic": "bug-a", "subject": "s", "text": "t", **base})["sent"] == 0   # not confirmed
        assert http("GET", "/confirm", query={"t": token})["headers"]["Location"].endswith("fix=1")
        assert len(m.sent) == 1                                                  # no team welcome
        assert app.handler({"action": "send", "id": "a1", "subject": "s", "text": "t", **base})["sent"] == 0          # no team email
        http("POST", "/join", {"email": "w@example.com", "topic": "bug-b"})      # a second fix: no new confirm needed
        assert t.items["m#w@example.com"]["topics"] == ["bug-a", "bug-b"] and len(m.sent) == 1
        r = app.handler({"action": "fixed", "topic": "bug-a", "subject": "Fixed", "text": "Update now", **base})
        assert r == {"ok": True, "sent": 1, "failed": 0} and t.items["m#w@example.com"]["topics"] == ["bug-b"]
        assert app.handler({"action": "fixed", "topic": "bug-a", "subject": "s", "text": "t", **base})["sent"] == 0   # once only
        app.handler({"action": "fixed", "topic": "bug-b", "subject": "Fixed", "text": "Update now", **base})
        assert "m#w@example.com" not in t.items                                  # nothing left to wait for: forgotten
    finally:
        del os.environ["TOPICS"], os.environ["FIX_URL"]


def test_fix_only_can_join_the_team_by_email_and_members_stay():
    t, m = fresh()
    app.time.sleep = lambda _: None
    os.environ["TOPICS"] = "bug-a"
    try:
        http("POST", "/join", {"email": "w@example.com", "topic": "bug-a"})
        http("GET", "/confirm", query={"t": token_from(m.sent[0])})
        t.items["m#w@example.com"]["last_mail"] = 0
        http("POST", "/join", {"email": "w@example.com", "name": "Wei", "show_name": True})
        assert t.items["m#w@example.com"]["fix_only"] is True                    # a form alone can't sign someone up
        assert json.loads(http("GET", "/members")["body"]) == {"names": []}
        http("GET", "/confirm", query={"t": token_from(m.sent[-1])})
        assert t.items["m#w@example.com"]["fix_only"] is False and "wants_team" not in t.items["m#w@example.com"]
        assert json.loads(http("GET", "/members")["body"]) == {"names": ["Wei"]}
        assert app.handler({"action": "fixed", "topic": "bug-a", "subject": "s", "text": "t", "base": "https://u.on.aws"})["sent"] == 1
        assert t.items["m#w@example.com"]["topics"] == []                        # a member stays a member
    finally:
        del os.environ["TOPICS"]


def test_fixed_retries_only_those_it_missed():
    t, m = fresh()
    app.time.sleep = lambda _: None
    for n in ("a", "b"):
        t.items[f"m#{n}@example.com"] = {"pk": f"m#{n}@example.com", "email": f"{n}@example.com", "status": "confirmed",
                                         "token": "x", "topics": ["bug-a"], "fix_only": True}
    real, event = app.mail, {"action": "fixed", "topic": "bug-a", "subject": "s", "text": "t", "base": "https://u.on.aws"}

    def flaky(to, *rest):
        if to == "a@example.com":
            raise OSError("bounced")
        real(to, *rest)
    app.mail = flaky
    try:
        assert app.handler(event)["failed"] == 1 and list(t.items) == ["m#a@example.com"]
    finally:
        app.mail = real
    assert app.handler(event) == {"ok": True, "sent": 1, "failed": 0} and not t.items


def test_resend_when_key_set():
    t, m = fresh()
    calls = []

    class Response:
        def __enter__(self): return self
        def __exit__(self, *a): return False
        def read(self): return b'{"id": "e1"}'

    def fake_urlopen(request, timeout=None):
        calls.append((request.full_url, request.get_header("Authorization"), json.loads(request.data)))
        return Response()

    real = app.urllib.request.urlopen
    app.urllib.request.urlopen = fake_urlopen
    os.environ["RESEND_API_KEY"] = "re_test"
    try:
        http("POST", "/join", {"email": "r@example.com"})
    finally:
        os.environ.pop("RESEND_API_KEY")
        app.urllib.request.urlopen = real
    assert len(m.sent) == 0 and len(calls) == 1                              # SES untouched
    url, auth, body = calls[0]
    assert url == "https://api.resend.com/emails" and auth == "Bearer re_test"
    assert body["to"] == ["r@example.com"] and body["from"] == "Team <team@example.com>"
    assert "/confirm?t=" in body["text"] and "Leave anytime:" in body["text"]
    assert body["headers"]["List-Unsubscribe-Post"] == "List-Unsubscribe=One-Click"


def test_a_second_bug_before_confirming_is_kept():
    t, m_ = fresh()
    os.environ["TOPICS"] = "bug-a, bug-b"
    try:
        for topic in ("bug-a", "bug-b", "bug-b"):
            assert http("POST", "/join", {"email": "two@example.com", "topic": topic})["statusCode"] == 200
        assert len(m_.sent) == 1 and t.items["m#two@example.com"]["topics"] == ["bug-a", "bug-b"]
        assert t.items["m#two@example.com"]["status"] == "pending" and t.items["m#two@example.com"]["fix_only"]
        http("GET", "/confirm", query={"t": token_from(m_.sent[0])})
        assert t.items["m#two@example.com"]["status"] == "confirmed" and t.items["m#two@example.com"]["topics"] == ["bug-a", "bug-b"]
    finally:
        del os.environ["TOPICS"]


def test_topics_come_from_the_site_and_survive_an_outage():
    real, calls = app.urllib.request.urlopen, []

    class Response:
        def __init__(self, text): self.text = text
        def __enter__(self): return self
        def __exit__(self, *_): return False
        def read(self, *_): return self.text

    def answer(text):
        def opened(url, timeout=0):
            calls.append(url)
            if text is None:
                raise OSError("down")
            return Response(text)
        app.urllib.request.urlopen = opened
        app._topics["at"] = 0
    os.environ.update(TOPICS="old", TOPICS_URL="https://site/topics.json")
    try:
        answer(None); assert app.topics_on() == {"old"}                       # never read yet: the list from the deploy
        answer(b'["bug-1", "Not a slug", "bug-2"]'); assert app.topics_on() == {"bug-1", "bug-2"}
        app.topics_on(); assert calls == ["https://site/topics.json"] * 2     # kept for five minutes
        answer(None); assert app.topics_on() == {"bug-1", "bug-2"}            # the site is down: the last good list
        answer(b"<html>"); assert app.topics_on() == {"bug-1", "bug-2"}
        answer(b"[]"); assert app.topics_on() == set()                        # everything is fixed
    finally:
        del os.environ["TOPICS"], os.environ["TOPICS_URL"]
        app.urllib.request.urlopen = real
        app._topics.update(at=0, found=None)


if __name__ == "__main__":
    for name, test in list(globals().items()):
        if name.startswith("test_"):
            test()
    print("join: all tests passed")
