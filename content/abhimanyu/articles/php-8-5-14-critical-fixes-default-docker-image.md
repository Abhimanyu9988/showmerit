---
title: 'PHP 8.5.14 Critical Fixes: Is Your Docker Image Affected?'
description: 'I pulled 20 official php fpm and apache Docker images, old and new, and none by itself meets the conditions of a critical bug fixed in PHP 8.5.14.'
read_next: circleci-images-old-node-26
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

I wanted to know if a plain `php:8.5-apache` container counts, so I pulled 20 official `fpm` and `apache` images, old and new, and read their settings. On its own, none of them
meets all the conditions of any of the five. Your app, your config or your MySQL server can add what's missing, though.

Upgrade anyway. There are [15 security fixes](https://www.securityweek.com/php-security-updates-resolve-critical-code-execution-vulnerabilities/) in this release and
I only looked at what the five critical ones need. I ran no exploits, so none of this proves your server is safe.

*Updated 19 December 2026: if you're here for Nextcloud or Friendica, get the new image first. They [turn the JIT on](https://github.com/Abhimanyu9988/showmerit/tree/main/labs/php-8-5-14-wordpress-nextcloud-drupal-images), PHP itself doesn't. WordPress has it off.*

## Upgrade first

1. Pull the new image and recreate your containers.
2. Ask the running one: `docker exec <container> php -v`.
3. Pinned to a full version? Change it to 8.2.37, 8.3.38, 8.4.29, 8.5.14 or 8.6.1.

Check that version. On the day of the release, one of my two machines couldn't find `php:8.6.1-fpm` yet
[while the other one got it](https://github.com/Abhimanyu9988/showmerit/actions/runs/50096013238).

I also compared every setting, loaded extension and built-in function of the old and new `fpm` images, on all five branches, and found 0 differences. That says
nothing about behavior, so still run your tests.

## Can't upgrade today? Look for these

| Bug | You're in the group if | Official image |
| --- | --- | --- |
| [CVE-2026-151113](https://www.cve.org/CVERecord?id=CVE-2026-151113) | PHP runs inside Apache and a PHP script handles your 400 error page. A PHP page for error 500 can do it too, if something in your app triggers it | no `ErrorDocument` line |
| [CVE-2026-150630](https://www.cve.org/CVERecord?id=CVE-2026-150630) | PHP runs inside Apache and a script pulled in with `virtual()` or a server-side include gets aborted | SSI off, `virtual()` there if your app calls it |
| [CVE-2026-128988](https://github.com/php/php-src/security/advisories/GHSA-8w5p-3fr7-83xp) | PHP or its shell uses an old character set like GBK, Big5 or Shift_JIS, and outside input reaches a shell command | `C.UTF-8` in PHP, ASCII in the shell |
| [CVE-2026-151070](https://www.cve.org/CVERecord?id=CVE-2026-151070) | a MySQL connection uses `gb18030`, and outside input goes into a query escaped by PHP | `utf8mb4` with MySQL 8.4's defaults |
| [CVE-2026-150691](https://github.com/php/php-src/security/advisories/GHSA-72xx-jh52-448m) | the OPcache JIT is on, processes share the OPcache, and one is killed in the middle of a compilation | JIT off |

On FPM the first two don't apply to you. On Apache, search your config and `.htaccess` files for `ErrorDocument` lines that point to a PHP script, and
your code for `virtual(`.

As a control, I built an 8.5.13 image with the JIT, server-side includes, a PHP error page and a GBK locale switched on. The same check found all four.

## Two that are easy to miss

**PHP says UTF-8 and the shell says GBK.** I started that control image, which has the GBK locale installed, with `LC_ALL=zh_CN.GBK` and asked PHP for its character set. It said `C.UTF-8`. Then I asked a
shell that PHP had started, and that one said `GBK`. So look at `LANG`, `LC_ALL` and `LC_CTYPE` in the web server's environment too, not only at what PHP tells you.

**MySQL's default can become yours.** I set the server's default to `gb18030` and connected without naming a character set. Both mysqli and
PDO ended up on `gb18030`, in an app that never mentions it. Set it yourself, one way or the other:

```php
$mysqli->set_charset('utf8mb4');
// or, with PDO, in the DSN:
// mysql:host=db;dbname=shop;charset=utf8mb4
```

8.5.14 still takes the server's default, like 8.5.13 did. The upgrade fixes the bug, not your character set.

## Check your own site

Copy [`probe.php`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/php-8-5-14-critical-fixes-default-docker-image/probe.php) to it, open it through the web
server, and delete it afterwards, because it prints your settings.

Or run the whole comparison. Docker and curl, about 4 minutes:

```bash
git clone https://github.com/Abhimanyu9988/showmerit
cd showmerit/labs/php-8-5-14-critical-fixes-default-docker-image
bash check.sh
```

These are the official `fpm` and `apache` images only. I didn't test the Alpine variants, or PHP from Debian, Ubuntu, Red Hat or a
hosting panel, and those can come with other defaults. I also didn't check that the fixes work, or what the other ten need. The
[changelog](https://www.php.net/ChangeLog-8.php#8.5.14) has the whole list. Both runs [gave the same results](https://github.com/Abhimanyu9988/showmerit/actions/runs/50096926555),
and the digest of every image is in
[`evidence/`](https://github.com/Abhimanyu9988/showmerit/tree/main/labs/php-8-5-14-critical-fixes-default-docker-image/evidence).

## Is the official php Docker image affected by the PHP 8.5.14 critical bugs?

Not on its own. I pulled 20 official php fpm and apache images, old and new, and none had everything any of the five bugs needs, though your app or MySQL server can add what's missing. Upgrade anyway, the release has 15 security fixes and I only looked at the five critical ones.
