# Do the official PHP Docker images meet the conditions of the five critical fixes of 17 December 2026?

Read the write-up: [PHP 8.5.14 Fixes Five Critical Bugs: What the Default Docker Image Already Avoids](https://showmerit.com/abhimanyu/articles/php-8-5-14-critical-fixes-default-docker-image/)

A no-cloud lab that **only reads settings**. It contains no exploit code and doesn't test whether the bugs or the fixes
work. It runs the official `php` images from before and after the release, asks each one, through its web server, for the
settings the five critical fixes depend on, and compares old with new.

## Run it

```bash
git clone https://github.com/Abhimanyu9988/showmerit
cd showmerit/labs/php-8-5-14-critical-fixes-default-docker-image
bash check.sh
```

Needs Docker and curl. 199 s and 238 s on GitHub's `ubuntu-latest`. Output goes to `evidence/local/`.

Only want to check your own site? Put [`probe.php`](probe.php) on it, open it **through the web server**, read it, and
delete it. It prints settings, so don't leave it there.

## The checks

| # | Check | How |
| --- | --- | --- |
| 1 | Defaults of 20 images: `fpm` and `apache` for 8.2.36, 8.3.37, 8.4.28, 8.5.13, 8.6.0 and for 8.2.37, 8.3.38, 8.4.29, 8.5.14, 8.6.1 | `probe.php` over HTTP (nginx in front of FPM); Apache modules and `ErrorDocument` lines from the container |
| 1b | Which version do the short tags (`php:8.5-fpm` and so on) give? | `PHP_VERSION` inside each |
| 2 | Controls: does the probe see each condition when it is there? | an 8.5.13 Apache image with the JIT, SSI, a PHP error page and a GBK locale switched on |
| 3 | Which character set does a MySQL connection get? (8.5.13 and 8.5.14 command-line images) | `charset.php` with mysqli and PDO against MySQL 8.4, with the server's default and with `gb18030` |
| 4 | What else does the upgrade change? | settings, extensions and function names of the old and new `fpm` images, compared |

## Results (2 runs on 2 runners, the same in both)

GitHub Actions run [50096926555](https://github.com/Abhimanyu9988/showmerit/actions/runs/50096926555), 17 December 2026.
`results.tsv` has 405 rows and the same SHA-256 in both runs (`5e3944fc...`), image digests included.

- **All 20 images:** JIT off, PHP's character set `C.UTF-8`, the shell's character set ASCII, no sendmail program.
- **The 10 Apache images:** PHP runs as an Apache module, no `ErrorDocument` line, the SSI module isn't loaded, and the
  `virtual()` function is there for an app to call.
- **Short tags:** all 10 gave the fixed version at 16:12 UTC.
- **MySQL 8.4:** `utf8mb4` by default. With the server set to `gb18030` and no charset in the app, mysqli and PDO both got
  `gb18030`; with `set_charset('utf8mb4')` or `charset=utf8mb4` in the DSN they got `utf8mb4`.
- **Old against new, `fpm` images only:** no difference in settings, extensions or function names on any of the five branches.

An earlier run the same day, [50096013238](https://github.com/Abhimanyu9988/showmerit/actions/runs/50096013238), doesn't
count: a script bug skipped the Apache images, and `php:8.6.1-fpm` was "not found" on one runner while the other got it.

`run.log` had Docker's layer download lines removed. The files were rebuilt from the job log and `results.tsv` checked
against the SHA-256 the lab printed.
