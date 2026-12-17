---
title: 'PHP 8.5.14 Fixes Five Critical Bugs: What the Default Docker Image Already Avoids'
description: PHP 8.2.37, 8.3.38, 8.4.29, 8.5.14 and 8.6.1 came out on 17 December 2026 with five critical fixes. The same
  day I checked 20 official PHP Docker images, twice, for the settings those five bugs need. On its own, no image met all
  the conditions of any of them, but your app, Apache config or MySQL server can add what's missing. Here is what to check, and why to upgrade anyway.
date: '2026-12-17'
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

PHP [released](https://www.php.net/archive/2026.php#2026-12-17-1) **8.2.37, 8.3.38, 8.4.29, 8.5.14 and 8.6.1** on 17 December 2026. They're security
releases, and five of the fixed bugs are rated critical. The day before, the PHP team
[wrote](https://www.php.net/archive/2026.php#2026-12-16-1) that the critical ones "require either non-default
configuration or uncommon setups".

So is a plain `php:8.5-apache` or `php:8.5-fpm` container one of those setups? I read the settings of the official
Docker images from before and after the release, on all five branches, twice, on two GitHub runners, the same day.
Both runs gave the same results.

**Upgrade either way.** The release has 15 security fixes, and I only looked at what the five critical ones need. This lab reads
settings. It doesn't attack anything, and it doesn't prove that a server is safe.

**TL;DR**
- Tested: 20 official images, `fpm` and `apache`, for 8.2.36, 8.3.37, 8.4.28, 8.5.13, 8.6.0 and the five new versions.
  2 runs on 2 runners ([run 50096926555](https://github.com/Abhimanyu9988/showmerit/actions/runs/50096926555)), all 405 result rows the same.
- **On its own, none of the 20 images meets all the conditions of any of the five critical bugs.** Your code and config can add
  what's missing.
- **Two checks are easy to get wrong.** PHP can say `C.UTF-8` while the shell it starts uses a legacy character set. And a
  MySQL connection takes the server's character set when your app doesn't name one.
- **In the `fpm` images, the upgrade changed no setting, loaded extension or function name** on any of the five branches. I didn't
  compare the `apache` images that way.
- The short tags I pulled (`php:8.5-fpm`, `php:8.5-apache` and the same for the other branches) already gave the fixed
  version at 16:12 UTC that day.

## What each critical bug needs, and what the image has

The middle column is what PHP's own CVE records say, as shown on the linked pages. The last column is what the lab read
through the web server, on all five branches, old and new. The MySQL row is a separate check, on the command-line images of 8.5.13 and
8.5.14 with MySQL 8.4.

| Fix | What it needs | Official image, as it comes |
| --- | --- | --- |
| [CVE-2026-151113](https://cve.threatint.com/CVE/CVE-2026-151113) | PHP as an Apache module, and an error page (`ErrorDocument 400`) handled by PHP. Other internal redirects need a trigger in the app. FPM isn't affected | `apache`: PHP is a module, no `ErrorDocument` line. `fpm`: not an Apache module |
| [CVE-2026-150630](https://www.strix.ai/cve/CVE-2026-150630) | PHP as an Apache module, and a script included with `virtual()` or a server-side include (SSI) that gets aborted. FPM isn't affected | `apache`: the SSI module isn't loaded, but `virtual()` is there if your app calls it. `fpm`: no `virtual()` |
| [CVE-2026-128988](https://www.strix.ai/cve/CVE-2026-128988) | A legacy character set such as GBK, Big5 or Shift_JIS in PHP or in the shell, and outside input that reaches a shell command | PHP uses `C.UTF-8`, the shell uses ASCII |
| [CVE-2026-151070](https://cve.threatint.com/CVE/CVE-2026-151070) | A MySQL connection that uses `gb18030`, and outside input in a query escaped by PHP | 8.5.13 and 8.5.14 with MySQL 8.4's defaults: the connection is `utf8mb4` |
| [CVE-2026-150691](https://cve.threatint.com/CVE/CVE-2026-150691) | The OPcache JIT switched on, processes that share the OPcache, and one of them killed in the middle of a compilation | JIT off |

To make sure "no" means no, I also built an 8.5.13 image with the JIT, SSI, a PHP error page and a GBK locale switched on.
The same check saw each of them.

If you run the Apache image, two rows depend on your own files. Look for `ErrorDocument` lines that point at a PHP
script, in the Apache config and in `.htaccess` files (the lab only read the Apache config), and for `virtual(` in your code.

## The two checks that can fool you

### PHP says UTF-8, the shell says GBK

I started the 8.5.13 Apache image with `LC_ALL=zh_CN.GBK`. Asking PHP for its character set wasn't enough:

| 8.5.13, Apache | PHP says | A shell started by PHP says |
| --- | --- | --- |
| Official image | `C.UTF-8` | ASCII |
| `LC_ALL=zh_CN.GBK` in the environment | `C.UTF-8` | **`GBK`** |
| The app calls `setlocale(LC_CTYPE, 'zh_CN.GBK')` | **`zh_CN.GBK`** | ASCII |

So check both: `setlocale(LC_CTYPE, 0)` in PHP, and the `LANG`, `LC_ALL` and `LC_CTYPE` variables the web server process got.

### The MySQL server can pick your character set

From 8.5.13 and 8.5.14 I connected with mysqli and PDO to MySQL 8.4, first with its defaults and then with the server started as
`--character-set-server=gb18030`:

| The app | Server default | Server on `gb18030` |
| --- | --- | --- |
| Names no character set | `utf8mb4` | **`gb18030`** |
| mysqli: `set_charset('utf8mb4')` | `utf8mb4` | `utf8mb4` |
| PDO: `charset=utf8mb4` in the DSN | `utf8mb4` | `utf8mb4` |

8.5.13 and 8.5.14 behaved the same, so this isn't something the upgrade changes. An app that never mentions `gb18030`
can still be using it. PDO also had emulated prepares on by default, which is one of the paths the
[CVE record](https://cve.threatint.com/CVE/CVE-2026-151070) names. Naming `utf8mb4` in the app settles the question.

## What else does the upgrade change?

In what I compared, nothing. I listed every setting with its value, every loaded extension and every built-in function
name in the old and the new `fpm` image of each branch, between 1,420 and 1,492 lines per version. There were 0 differences
on all five. That doesn't cover changes in behavior, so run your own tests before production.

One more thing the lab showed: the `php:8.6` images, `fpm` and `apache`, are thread-safe builds, and the 8.2 to 8.5 ones
aren't. One of the other fixes, CVE-2026-150185 in the [changelog](https://www.php.net/ChangeLog-8.php#8.6.1), is a hang on
thread-safe builds.

## What to do now

1. Pull the new image and recreate your containers. Then ask the running one: `docker exec <container> php -v`.
2. Pinned to a full version? Change it to 8.2.37, 8.3.38, 8.4.29, 8.5.14 or 8.6.1.
3. Can't upgrade yet? Go through the table above, starting with the JIT, `ErrorDocument` and the MySQL character set.

In an earlier run that day, started at 16:05 UTC, `php:8.6.1-fpm` was "not found" on one runner while the other one got it ([run 50096013238](https://github.com/Abhimanyu9988/showmerit/actions/runs/50096013238)). So check the version, not only the pull.

## What this lab didn't test

- **The bugs themselves.** There's no exploit code here, and I didn't check that the fixes work.
- **The other ten security fixes** in the release, and what they need. The
  [changelog](https://www.php.net/ChangeLog-8.php#8.5.14) lists all 15.
- **PHP from anywhere else:** Debian, Ubuntu or Red Hat packages, Alpine images, hosting panels, Windows. Their defaults can differ.
- **Your app.** Frameworks and plugins can set a locale, turn on the JIT or add error pages.

## Run it yourself

```bash
git clone https://github.com/Abhimanyu9988/showmerit
cd showmerit/labs/php-8-5-14-critical-fixes-default-docker-image
bash check.sh
```

Docker and curl, 199 and 238 seconds on the two runners. To check your own site, copy
[`probe.php`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/php-8-5-14-critical-fixes-default-docker-image/probe.php) to it, open it
through the web server and delete it afterwards, because it prints your settings. Both runs, with the digest of every
image, are in [`evidence/`](https://github.com/Abhimanyu9988/showmerit/tree/main/labs/php-8-5-14-critical-fixes-default-docker-image/evidence).
