# Do WordPress, Nextcloud, Drupal and other official app images meet a condition of the five critical PHP fixes of 17 December 2026?

Read the write-up: [PHP 8.5.14 Critical Fixes: Is Your Docker Image Affected?](https://showmerit.com/abhimanyu/articles/php-8-5-14-critical-fixes-default-docker-image/)

A no-cloud lab that **only reads settings**. It contains no exploit code and doesn't test whether the bugs or the fixes work.
It starts official app images that are built on PHP, asks each one, through its web server, for the settings the five fixes
depend on, and notes which PHP version it ships. The plain `php` images are in
[another lab](../php-8-5-14-critical-fixes-default-docker-image/).

## Run it

```bash
git clone https://github.com/Abhimanyu9988/showmerit
cd showmerit/labs/php-8-5-14-wordpress-nextcloud-drupal-images
bash check.sh
```

Needs Docker and curl, and about 15 minutes on GitHub's `ubuntu-latest`. Output goes to `evidence/local/`.

## Results (2 runs on 2 runners, the same in both)

GitHub Actions run [50257060311](https://github.com/Abhimanyu9988/showmerit/actions/runs/50257060311), 18 December 2026, 08:28
to 08:43 UTC. `results.tsv` has the same SHA-256 in both runs (`dbf8559c...`).

Run again on 19 December (18 December 23:54 UTC), run [50413949972](https://github.com/Abhimanyu9988/showmerit/actions/runs/50413949972): the same in both runs, and the
same as below. Only `drupal:fpm` had been rebuilt since.

- **PHP version:** 21 images of 12 apps ship a fixed PHP. All were built on 17 December between 15:11 and 15:43 UTC.
- **JIT on:** Nextcloud (`latest`, `34-apache`, `33-apache`, `fpm`) and Friendica (`latest`, `fpm`). Both set it in
  `/usr/local/etc/php/conf.d/opcache-recommended.ini`. Off in the other 15. A `zz-jit-off.ini` with `opcache.jit=disable`
  switches it off in both `latest` images, mounted into a new container or copied into a running one and restarted. The installed
  Nextcloud was still installed after that.
- **Error pages:** no `ErrorDocument` line in any image as it comes. Nextcloud writes two into `.htaccess` when it is
  installed, for 403 and 404.
- **Server-side includes:** the module isn't loaded in any of the 14 Apache images.
- **Character set:** `C.UTF-8` in PHP and ASCII in the shell, everywhere.
- **WordPress and MySQL:** the connection is `utf8mb4`, also on a MySQL 8.4 server whose default is `gb18030`.
- **One-line check** (`php -d opcache.enable_cli=1 -r ...`): gave the same version and JIT state as the web server in all 21.
- **`joomla:fpm`** was built in September 2021 and has PHP 7.3.30. `joomla:php8.4-fpm` is current.

## Limits

- Joomla, Backdrop and Monica want a database before they start, so only their web server was started.
- `virtual-calls.txt` lists code that looks like a `virtual()` call, in the web folder only. In phpMyAdmin it's a wrapper
  function in a library, in MediaWiki only comments. PostfixAdmin and Monica keep most of their code outside that folder.
- No plugins, themes or extra apps. Other tags, Alpine variants and other people's images can differ.
- For `joomla:fpm` the one-line check prints an error into `results.tsv`: PHP 7.3 has no such function in that image.

Three earlier runs don't count: [50252326025](https://github.com/Abhimanyu9988/showmerit/actions/runs/50252326025) couldn't read
the installed Nextcloud, [50254302646](https://github.com/Abhimanyu9988/showmerit/actions/runs/50254302646) stopped on a script error, and
[50254460719](https://github.com/Abhimanyu9988/showmerit/actions/runs/50254460719) used the wrong port for YOURLS and didn't test the copied file yet. Where they overlap, the results are the same.

`results.tsv` was rebuilt from the job log and checked against the SHA-256 the lab printed.
