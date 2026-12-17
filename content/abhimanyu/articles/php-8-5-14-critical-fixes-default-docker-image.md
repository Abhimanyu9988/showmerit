---
title: 'PHP 8.5.14 Critical Fixes: Is Your Docker Image Affected?'
description: 'PHP 8.5.14 fixes five critical bugs. The official Docker images don''t meet the conditions for any of them on their own, but your own settings can. What to check.'
date: '2026-12-18'
author: Abhimanyu Bajaj
tags:
- php
- docker
- security
- upgrades
lab_url: https://github.com/Abhimanyu9988/showmerit/tree/main/labs/php-8-5-14-critical-fixes-default-docker-image
evidence_url: https://github.com/Abhimanyu9988/showmerit/tree/main/labs/php-8-5-14-critical-fixes-default-docker-image/evidence
laptop_text: Pulls the official PHP images from before and after the 17 December 2026 security release, reads the settings
  the five critical fixes depend on through the web server, and compares old with new. Reads settings only, no exploit
  code. Free, no cloud account. Needs Docker and curl; took 199 s on a GitHub runner.
---

Five critical bugs in PHP, fixed on 17 December in [8.2.37, 8.3.38, 8.4.29, 8.5.14 and 8.6.1](https://www.php.net/archive/2026.php#2026-12-17-1). The PHP team said
[the day before](https://www.php.net/archive/2026.php#2026-12-16-1) that they "require either non-default configuration or uncommon setups".

So is a plain `php:8.5-apache` container an uncommon setup? I pulled 20 official images, old and new, and looked.

**It isn't. On its own, none of the 20 meets all the conditions of any of the five.** But your app or your config can add what's missing.

Upgrade anyway. There are 15 security fixes in this release and I only looked at what the five critical ones need. I read settings. I didn't attack anything, so
this doesn't prove your server is safe.

## Upgrade first

1. Pull the new image and recreate your containers.
2. Ask the running one: `docker exec <container> php -v`.
3. Pinned to a full version? Change it to 8.2.37, 8.3.38, 8.4.29, 8.5.14 or 8.6.1.

Do check the version. On the day of the release, one of my two machines couldn't find `php:8.6.1-fpm` yet
[while the other one got it](https://github.com/Abhimanyu9988/showmerit/actions/runs/50096013238).

Worried it changes something else? I compared every setting, loaded extension and built-in function of the old and new `fpm` images, on all five branches. 0
differences. That says nothing about behavior, so still run your tests.

## Can't upgrade today? Look for these

| Bug | You're in the group if | Official image |
| --- | --- | --- |
| [CVE-2026-151113](https://cve.threatint.com/CVE/CVE-2026-151113) | PHP runs inside Apache and a PHP script handles your 400 error page. Other internal redirects need a trigger in the app | no `ErrorDocument` line |
| [CVE-2026-150630](https://www.strix.ai/cve/CVE-2026-150630) | PHP runs inside Apache and a script pulled in with `virtual()` or a server-side include gets aborted | SSI off, `virtual()` there if your app calls it |
| [CVE-2026-128988](https://www.strix.ai/cve/CVE-2026-128988) | PHP or its shell uses an old character set like GBK, Big5 or Shift_JIS, and outside input reaches a shell command | `C.UTF-8` in PHP, ASCII in the shell |
| [CVE-2026-151070](https://cve.threatint.com/CVE/CVE-2026-151070) | a MySQL connection uses `gb18030`, and outside input goes into a query escaped by PHP | `utf8mb4` with MySQL 8.4's defaults |
| [CVE-2026-150691](https://cve.threatint.com/CVE/CVE-2026-150691) | the OPcache JIT is on, processes share the OPcache, and one is killed in the middle of a compilation | JIT off |

On FPM the first two don't apply to you. On Apache, search your config and `.htaccess` files for `ErrorDocument` lines that point to a PHP script, and
your code for `virtual(`.

To be sure a "no" was a real no, I also built an image with all of that switched on. The same check saw every one of them.

## Two of these fooled a quick check

**PHP says UTF-8 and the shell says GBK.** I started the 8.5.13 Apache image with `LC_ALL=zh_CN.GBK` and asked PHP for its character set. `C.UTF-8`, all good. Then I asked a
shell that PHP had started. `GBK`. So look at `LANG`, `LC_ALL` and `LC_CTYPE` in the web server's environment too, not only at what PHP tells you.

**Your MySQL server can choose for you.** I set the server's default to `gb18030` and connected without naming a character set, which is easy to do. Both mysqli and
PDO ended up on `gb18030`. An app that has never mentioned it can be using it. One line settles that:

```php
$mysqli->set_charset('utf8mb4');
// or, with PDO, in the DSN:
// mysql:host=db;dbname=shop;charset=utf8mb4
```

8.5.13 and 8.5.14 do the same here, so upgrading won't change it for you.

## Check your own site

Copy [`probe.php`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/php-8-5-14-critical-fixes-default-docker-image/probe.php) to it, open it through the web
server, and delete it afterwards, because it prints your settings.

Or run the whole comparison. Docker and curl, about 4 minutes:

```bash
git clone https://github.com/Abhimanyu9988/showmerit
cd showmerit/labs/php-8-5-14-critical-fixes-default-docker-image
bash check.sh
```

These are the official `fpm` and `apache` images only. PHP from Debian, Ubuntu, Red Hat, Alpine images or a hosting panel can come with other defaults, and a
framework can switch any of this on. I also didn't check that the fixes work, or what the other ten need. The
[changelog](https://www.php.net/ChangeLog-8.php#8.5.14) lists all 15. Both runs [gave the same results](https://github.com/Abhimanyu9988/showmerit/actions/runs/50096926555),
and the digest of every image is in
[`evidence/`](https://github.com/Abhimanyu9988/showmerit/tree/main/labs/php-8-5-14-critical-fixes-default-docker-image/evidence).
