# Joinbox

A free, self-hosted "join the team" list for your site, on your own AWS account. No newsletter service, no monthly fee,
and your members' emails never leave your account.

It runs ShowMerit's [Join the team](https://showmerit.com/join/) page.

## What you get

- **A join form** for any static site (GitHub Pages works). People confirm by email before they're on the list.
- **A public team list**: names of members who chose to show theirs.
- **Notes**: people tell you what they want, when they join or anytime after.
- **Updates and alerts**: email every confirmed member from a script or a scheduled job. The same update never goes out twice.
- **Leave in one click**: every email has a leave link, and mail apps show an Unsubscribe button.

## What it costs

At a small list's size it stays inside AWS's free allowances for Lambda, DynamoDB and API Gateway. Email goes through
Amazon SES at about $0.10 per 1,000 emails. Check current AWS pricing for your region.

## How it works

| Part | Job |
| --- | --- |
| `app.py` | One Lambda function: join, confirm, leave, the team list, fix alerts, and private send, fixed, count and notes actions |
| `main.tf` | Terraform: the table, the function, an HTTP API in front, and your SES sending domain |
| `tests/test_app.py` | Runs with no AWS account: `python tests/test_app.py` |

Anyone can reach the join, confirm, leave and team-list routes. Sending, counting and reading notes need an AWS
identity that may invoke the function, so they never sit on the public API.

Built-in limits: one confirm email a day per address, a cap on confirm emails per hour, a hidden field that catches
bots, and API throttling. Unconfirmed sign-ups delete themselves after 7 days.

## Use it

1. Add it to your Terraform, setting your own values:

   ```hcl
   module "join" {
     source      = "github.com/Abhimanyu9988/showmerit//join"
     domain      = "example.com"
     from        = "Example team <team@example.com>"
     site_name   = "the Example team"
     site_origin = "https://example.com"
     thanks_url  = "https://example.com/join/?welcome=1"
     left_url    = "https://example.com/join/?left=1"
     leave_page  = "https://example.com/join/?leave="
     error_url   = "https://example.com/join/?link=expired"
   }
   ```

2. Apply it, then add the three `dkim_records` it outputs to your domain's DNS.
3. Ask AWS to move your account's SES out of the sandbox, so you can email anyone, not only verified addresses.
4. From your page, `POST` JSON `{"email", "name", "show_name", "note"}` to `<endpoint>/join`, and read names from
   `<endpoint>/members`. ShowMerit's page (`static/join.js` in this repo) is a working example.
5. To email everyone, invoke the function with
   `{"action": "send", "id": "unique-id", "subject": "...", "text": "...", "base": "<endpoint>"}`.

## Your members' data

Emails, names and notes stay in your DynamoDB table, encrypted at rest. You're responsible for telling people what you
store and why, and for local rules such as the GDPR. The join form should say it plainly.

MIT licensed.


## "Tell me when it's fixed"

List slugs in `topics`, or put them in a JSON list on your site and pass its address as `topics_url` (then a new one needs no deploy), and `POST` `{"email", "topic"}` to `/join`. That person confirms by email and gets nothing else from
you. When the fix is out, invoke `{"action": "fixed", "topic": "...", "subject": "...", "text": "...", "base": "<endpoint>"}`:
everyone waiting gets one email, and whoever asked for nothing else is deleted. Running it again reaches only people it missed.

## Sending through Resend instead of SES

Amazon SES starts in a sandbox and AWS can deny production access. To skip that, create a Resend API key and pass it as
`resend_api_key` (ShowMerit's workflow reads the `RESEND_API_KEY` repository secret). With a key set, the Lambda sends
every email through Resend's HTTPS API with the same text and one-click unsubscribe headers, and ShowMerit's
`tools/join_resend.py` adds showmerit.com to Resend, creates the DNS records it asks for at Porkbun, and asks Resend to
verify. Without a key nothing changes.
