---
title: 'PHP 8.5.14 Critical Fixes: Is Your Docker Image Affected?'
description: 'PHP 8.5.14 fixes five critical bugs. The plain PHP images meet the conditions for none of them, but Nextcloud and Friendica turn the JIT on.'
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
meets all the conditions of any of the five. Your app, your config or your MySQL server can add what's missing, though. The Nextcloud and Friendica images [already switch on one of the settings](#wordpress-nextcloud-and-other-app-images).

Upgrade anyway. There are [15 security fixes](https://www.securityweek.com/php-security-updates-resolve-critical-code-execution-vulnerabilities/) in this release and
I only looked at what the five critical ones need. I ran no exploits, so none of this proves your server is safe.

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

## WordPress, Nextcloud and other app images

Maybe you never pulled `php` yourself and only run an app that's built on it. So on the morning of 18 December I
[checked 21 of those images too](https://github.com/Abhimanyu9988/showmerit/actions/runs/50257060311), from 12 apps. Nextcloud and Friendica turn the JIT on, which PHP itself leaves off. That's part of what CVE-2026-150691 needs, not all of it.

| App | Tags I checked | PHP inside | JIT |
| --- | --- | --- | --- |
| Nextcloud | `latest`, `34-apache`, `fpm` | 8.5.14 | **on** |
| Nextcloud | `33-apache` | 8.4.29 | **on** |
| Friendica | `latest`, `fpm` | 8.4.29 | **on** |
| WordPress, phpMyAdmin | `latest`, `fpm` | 8.3.38 | off |
| MediaWiki, Backdrop | `latest` | 8.3.38 | off |
| Drupal | `latest`, `fpm` | 8.5.14 | off |
| YOURLS | `latest` | 8.5.14 | off |
| Joomla | `latest`, `php8.4-fpm` | 8.4.29 | off |
| Matomo | `latest`, `fpm` | 8.4.29 | off |
| PostfixAdmin | `latest` | 8.4.29 | off |
| Monica | `latest` | 8.2.37 | off |

Every one of them already has a fixed PHP. They were rebuilt on the afternoon of the release. The container you started last week still has the old one, so ask it:

```bash
docker exec <container> php -d opcache.enable_cli=1 -r 'echo PHP_VERSION, " JIT ", (opcache_get_status(false)["jit"]["on"] ?? false) ? "on" : "off";'
```

Don't go by the `opcache.jit` setting alone. In the WordPress image it says `tracing` and the JIT is still off, because its buffer is 0.

If the check shows an old PHP, pull the new image and recreate the container. Stay on the major version you run now, so `nextcloud:33-apache` and not `latest`. Otherwise
you can get a new Nextcloud together with the new PHP.

If the upgrade has to wait and the JIT is on, switch it off in the container you already have:

```bash
echo "opcache.jit=disable" > zz-jit-off.ini
docker cp zz-jit-off.ini <container>:/usr/local/etc/php/conf.d/
docker restart <container>
```

The check then said `off` for both Nextcloud and Friendica. It covers that one bug, not the other 14, and it's gone once you recreate the container.

One tag I left out of the table: `joomla:fpm`. It still downloads, but it was built in September 2021 and has PHP 7.3.30 inside, so pulling it again changes
nothing. `joomla:php8.4-fpm` is the current one.

None of the 14 Apache images sends error 400 or 500 to a PHP page or has server-side includes on. WordPress kept its MySQL connection on `utf8mb4` even when I set the server to
`gb18030`. I had no plugins or extra apps installed, and I didn't go through every app's code for `virtual(`.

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

Or run the whole comparison of the plain images. Docker and curl, about 4 minutes:

```bash
git clone https://github.com/Abhimanyu9988/showmerit
cd showmerit/labs/php-8-5-14-critical-fixes-default-docker-image
bash check.sh
```

Both scripts use official `fpm` and `apache` images only. I didn't test the Alpine variants, or PHP from Debian, Ubuntu, Red Hat or a
hosting panel, and those can come with other defaults. I also didn't check that the fixes work, or what the other ten need. The
[changelog](https://www.php.net/ChangeLog-8.php#8.5.14) has the whole list. The app images have [their own lab](https://github.com/Abhimanyu9988/showmerit/tree/main/labs/php-8-5-14-wordpress-nextcloud-drupal-images). For the plain ones, both runs [gave the same results](https://github.com/Abhimanyu9988/showmerit/actions/runs/50096926555),
and the digest of every image is in
[`evidence/`](https://github.com/Abhimanyu9988/showmerit/tree/main/labs/php-8-5-14-critical-fixes-default-docker-image/evidence).
