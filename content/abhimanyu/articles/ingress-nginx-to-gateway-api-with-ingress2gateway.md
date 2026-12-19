---
title: 'Ingress NGINX to Gateway API with ingress2gateway 1.2: 17 of 23 Requests Matched, and a One-Rule Fix for Rewrites'
description: Ingress NGINX is retired, and ingress2gateway converts its Ingress objects to Gateway API. I ran Ingress NGINX
  and Envoy Gateway side by side in a kind cluster, converted 8 everyday setups with ingress2gateway v1.2.0 and sent both
  the same 23 requests. 17 matched on all five things checked. The tool flagged the regex rewrite itself, and one Gateway API rule fixed
  it (4 of 4). Three small differences had no warning, and they're easy to test for.
date: '2026-12-10'
author: Abhimanyu Bajaj
read_next: kubernetes-1-38-upgrade-checks-rc-1-vs-1-37
tags:
- kubernetes
- gateway-api
- ingress-nginx
- envoy-gateway
lab_url: https://github.com/Abhimanyu9988/showmerit/tree/main/labs/ingress-nginx-to-gateway-api-with-ingress2gateway
evidence_url: https://github.com/Abhimanyu9988/showmerit/tree/main/labs/ingress-nginx-to-gateway-api-with-ingress2gateway/evidence
laptop_text: Makes a throwaway kind cluster, installs Ingress NGINX, Envoy Gateway and ingress2gateway, converts 8 Ingress
  setups, sends the same 23 requests to both controllers, compares every answer, applies the rewrite fix, and deletes the
  cluster. Free, no cloud account. Needs Docker, kind, kubectl, helm, jq, curl and Go.
fix_alert:
  bug: https://github.com/kubernetes-sigs/ingress2gateway/issues/429
  name: "Converted redirects keep the query string, and the tool doesn't warn you"
  product: ingress2gateway
---
Web traffic coming into a Kubernetes cluster usually walks through a front door first. For about half of cloud native
environments, that door has been Ingress NGINX. In March 2026 the Kubernetes project retired it: no more releases, no
bug fixes, no security patches. The Kubernetes Steering and Security Response Committees put it plainly: none of the
alternatives is a drop-in replacement, and moving takes planning.

The official helper for that move is **ingress2gateway**. You give it your Ingress objects, annotations included, and it
prints Gateway API objects. Since 1.0 it understands more than 30 Ingress NGINX annotations. The question I wanted
answered is the one a team asks the night before the switch: **if I apply what it prints, does my traffic behave the same?**

So I didn't compare YAML. I ran both front doors in one cluster and sent them the same requests.

**17 of 23 requests matched on all five things the lab checks:** status, `Location`, the CORS
allow-origin header, which app answered and the path it saw. The 3 that changed the most, a regex rewrite, are the ones the tool
warned about itself, and one Gateway API rule made them match (4 of 4). Three smaller differences came with no warning,
so they're worth one test each before you cut over.

**TL;DR**
- **Matched out of the box, every request:** a plain host, a full-path rewrite, CORS on real (non-preflight) requests,
  a header canary (all 4 requests, including `never` and an unknown value) and a trailing-slash path. The permanent
  redirect and app-root matched too, except when the request carried a query string.
- **Flagged by the tool:** `rewrite-target: /$2` with a regex capture group. Unchanged output, the app saw `/api/users`
  instead of `/users` (3 requests). ingress2gateway printed `Path rewrites with capture group references are not supported`.
  **Fix:** PathPrefix `/api` + URLRewrite `ReplacePrefixMatch: /`, then 4 of 4 matched.
- **No warning, small, testable:** redirects carried the query string on Gateway API (`/anything?ref=mail` went to
  `https://example.com/new?ref=mail`, Ingress NGINX sent `https://example.com/new`; same for app-root), and the CORS
  preflight answered `200` instead of `204`, with the same allowed origin.
- **Setup:** Ingress NGINX **controller-v1.15.1**, Envoy Gateway **v1.10.0**, ingress2gateway **v1.2.0** with default
  flags, a kind cluster (Kubernetes v1.34.0), 2 runs with identical results. Plain HTTP only.

New to this? Here's a one-minute explainer first: **[Ingress NGINX retired: what replaces it? (YouTube Short)](https://youtube.com/shorts/xMaYhKjxX-4)**.

## Before you migrate: four checks from this lab

- **Read the tool's notes, they're accurate.** Every behaviour change in a rewrite was announced. The notes also said
  per-host self-signed TLS isn't translated, URL normalization can't be configured in Gateway API, and two routes use
  case-insensitive regex matches.
- **Turn capture-group rewrites into prefix rewrites.** The common "strip `/api`" pattern (`use-regex` plus
  `rewrite-target: /$2`) maps to one Gateway API filter, shown below.
- **If anything downstream reads redirect URLs, send one with a query string.** Gateway API kept `?ref=mail` and
  `?a=1`; Ingress NGINX dropped them. Keeping them is often what you want (campaign tags survive), but check.
- **If a browser client is strict about preflight codes, send one OPTIONS request.** Both answers allowed the origin;
  only the status differed (`204` vs `200`). Browsers accept either as success.

## Why this matters now

The [retirement announcement](https://kubernetes.io/blog/2025/11/11/ingress-nginx-retirement/) set the date: after
March 2026, no further releases, bug fixes or security updates. The January
[statement from the Steering and Security Response Committees](https://kubernetes.io/blog/2026/01/29/ingress-nginx-statement/)
calls Ingress NGINX critical infrastructure for about half of cloud native environments and says staying on it leaves
users exposed.

[Ingress2Gateway 1.0](https://kubernetes.io/blog/2026/03/20/ingress2gateway-1-0-release/), released by SIG Network on
20 March 2026, went from 3 supported Ingress NGINX annotations to over 30, and describes itself as a migration assistant,
not a one-shot replacement. This lab uses v1.2.0, the version the lab pins by default.

## A few words first

- **Ingress** is the older Kubernetes object for "send requests for this host and path to that service". Most of the
  interesting behaviour lived in controller-specific annotations such as `nginx.ingress.kubernetes.io/rewrite-target`.
- **Gateway API** is its successor: a `Gateway` (the front door) and `HTTPRoute`s (the rules). Rewrites, redirects,
  CORS and header matches are typed fields instead of annotations, so any implementation can read them.
- **Envoy Gateway** is the Gateway API implementation used here. The converted routes are standard Gateway API, so
  another implementation may answer some edge cases differently.

## How the lab works

[`check.sh`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/ingress-nginx-to-gateway-api-with-ingress2gateway/check.sh)
creates a kind cluster and calls
[`run.sh`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/ingress-nginx-to-gateway-api-with-ingress2gateway/run.sh),
which:

1. Installs Ingress NGINX and Envoy Gateway side by side, plus two echo apps (`echo-a`, `echo-b`) that reply with the
   path they received.
2. Applies [8 everyday Ingress setups](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/ingress-nginx-to-gateway-api-with-ingress2gateway/ingresses.yaml),
   one host each: plain, regex rewrite with a capture group, full-path rewrite, permanent redirect, CORS, header canary,
   app-root, and a path written with a trailing slash.
3. Converts them with ingress2gateway (`--providers=ingress-nginx`, default flags), saves the
   [output](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/ingress-nginx-to-gateway-api-with-ingress2gateway/evidence/run1/gateway-api.yaml)
   and the [tool's notes](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/ingress-nginx-to-gateway-api-with-ingress2gateway/evidence/run1/ingress2gateway-notes.txt),
   and applies the output without edits.
4. Sends the [23 requests](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/ingress-nginx-to-gateway-api-with-ingress2gateway/requests.tsv)
   to both controllers from a pod inside the cluster and compares five things: status, `Location`,
   `Access-Control-Allow-Origin`, which app answered, and the path the app saw.
5. Applies the fix for the flagged rewrite and sends those 4 requests again.

GitHub Actions ran it twice
([run 47899553952](https://github.com/Abhimanyu9988/showmerit/actions/runs/47899553952)); both runs produced the same
results, row for row, and the same 9 Gateway API objects.

## What the requests showed

![The 23 requests with what Ingress NGINX and Gateway API returned for each; the 6 that differ are highlighted, from evidence/run1/converted.tsv](/abhimanyu/articles/ingress-nginx-to-gateway-api-with-ingress2gateway/summary.png)

| Setup | Requests | Same | What differed |
| --- | --- | --- | --- |
| Plain host | 2 | 2 | — |
| Regex rewrite `/$2` | 4 | 1 | App saw the full path (`/api/users`, `/api`, `/api/users/7?x=1`); `/apix` was 404 on both |
| Full-path rewrite `/` | 2 | 2 | — |
| Permanent redirect | 2 | 1 | Gateway API kept `?ref=mail` on the `Location` |
| CORS | 3 | 2 | Preflight `204` vs `200`, same allowed origin |
| Header canary | 4 | 4 | — |
| App-root `/app` | 3 | 2 | Gateway API kept `?a=1` on the `Location` |
| Trailing-slash path | 3 | 3 | — |
| **Total** | **23** | **17** | |

The full table, both runs, is in
[`run1/converted.tsv`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/ingress-nginx-to-gateway-api-with-ingress2gateway/evidence/run1/converted.tsv)
and [`run2/converted.tsv`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/ingress-nginx-to-gateway-api-with-ingress2gateway/evidence/run2/converted.tsv).

The canary result is the one I expected to break, and it didn't. With `canary-by-header`, Ingress NGINX sent the
request to the canary for `X-Canary: always` and to the main app for no header, `never` and `yes`. The converted route
did the same for all four: `echo-b` for `always`, `echo-a` for the other three.

## The rewrite, and the fix

The Ingress used the classic pattern:

```yaml
nginx.ingress.kubernetes.io/use-regex: "true"
nginx.ingress.kubernetes.io/rewrite-target: /$2
# path: /api(/|$)(.*)
```

ingress2gateway converted the match to a case-insensitive regular expression but couldn't carry the `$2` reference,
and said so:

```
Failed to apply metadata.annotations."nginx.ingress.kubernetes.io/rewrite-target" from rewrite-target from Ingress
lab/rewrite: Path rewrites with capture group references are not supported
```

So the route matched, but the app received the original path. The Gateway API way to strip a prefix is a prefix match
plus a URL rewrite. The lab applied this to the converted HTTPRoute
([`rewrite-fix.json`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/ingress-nginx-to-gateway-api-with-ingress2gateway/evidence/run1/rewrite-fix.json)):

```yaml
matches:
  - path: { type: PathPrefix, value: /api }
filters:
  - type: URLRewrite
    urlRewrite:
      path: { type: ReplacePrefixMatch, replacePrefixMatch: / }
```

After that, all 4 rewrite requests matched Ingress NGINX: `/users`, `/`, `/users/7?x=1`, and a 404 for `/apix`
([`fixed.tsv`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/ingress-nginx-to-gateway-api-with-ingress2gateway/evidence/run1/fixed.tsv)).
A prefix match also stops `/apix` from matching, as the regex did.

## The three quiet differences

These came with no note from the tool, and each is small:

- **Redirects keep the query string (2 requests).** `permanent-redirect: https://example.com/new` sent `/anything?ref=mail` to
  `https://example.com/new` on Ingress NGINX and to `https://example.com/new?ref=mail` on Gateway API. App-root did the
  same: `/?a=1` went to `/app` versus `/app?a=1`. Both stayed `301` and `302`.
- **CORS preflight status (1 request).** An `OPTIONS` request with an allowed `Origin` got `204` from Ingress NGINX and `200` from
  Gateway API. Both returned `Access-Control-Allow-Origin: https://app.example.com`, and a request from another origin got
  no CORS header on either.

None of these broke a request in this lab. They're the kind of thing a monitoring check, a redirect test or a strict
client notices first, so one request each settles it for your setup.

## What this lab doesn't cover

- **HTTPS.** The tool notes that per-host self-signed TLS isn't translated, so this lab tested plain HTTP. If you
  terminate TLS on the controller, plan the Gateway listeners and certificates yourself.
- **Other implementations.** The Gateway API output is standard, but redirect and preflight details are answered by
  the implementation; this lab used Envoy Gateway v1.10.0 only.
- **Every annotation.** 8 setups and 23 requests, not the full list the tool supports. The lab is built to add more:
  one Ingress in `ingresses.yaml`, one line per request in `requests.tsv`.

## Try it yourself

Clone the repo and run `bash check.sh` in
[the lab folder](https://github.com/Abhimanyu9988/showmerit/tree/main/labs/ingress-nginx-to-gateway-api-with-ingress2gateway).
It makes a kind cluster, does everything above, and deletes the cluster. Add your own Ingress objects to
`ingresses.yaml` and your own requests to `requests.tsv`, and you get the same side-by-side table for your setup before
you switch anything in production.
