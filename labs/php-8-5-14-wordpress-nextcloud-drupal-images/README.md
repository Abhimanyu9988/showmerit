# Do WordPress, Nextcloud, Drupal and other official app images meet a condition of the five critical PHP fixes of 17 December 2026?

Read the write-up: [PHP 8.5.14 Critical Fixes: Is Your Docker Image Affected?](https://showmerit.com/abhimanyu/articles/php-8-5-14-critical-fixes-default-docker-image/#wordpress-nextcloud-and-other-app-images)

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

Needs Docker and curl, and about 13 minutes on GitHub's `ubuntu-latest`. Output goes to `evidence/local/`.

## Results (2 runs on 2 runners, the same in both)

GitHub Actions run [50254460719](https://github.com/Abhimanyu9988/showmerit/actions/runs/50254460719), 18 December 2026, 08:11
to 08:25 UTC. `results.tsv` has the same SHA-256 in both runs (`66b520ae...`).

- **PHP version:** 20 images of 11 apps ship a fixed PHP. All were built on 17 December between 15:11 and 15:43 UTC.
- **JIT on:** Nextcloud (`latest`, `34-apache`, `33-apache`, `fpm`) and Friendica (`latest`, `fpm`). Both set it in
  `/usr/local/etc/php/conf.d/opcache-recommended.ini`. Off in the other 14. A `zz-jit-off.ini` with `opcache.jit=disable`
  switches it off in both `latest` images.
- **Error pages:** no `ErrorDocument` line in any image as it comes. Nextcloud writes two into `.htaccess` when it is
  installed, for 403 and 404.
- **Server-side includes:** the module isn't loaded in any of the 13 Apache images.
- **Character set:** `C.UTF-8` in PHP and ASCII in the shell, everywhere.
- **WordPress and MySQL:** the connection is `utf8mb4`, also on a MySQL 8.4 server whose default is `gb18030`.
- **One-line check** (`php -d opcache.enable_cli=1 -r ...`): gave the same version and JIT state as the web server in all 20.
- **`joomla:fpm`** was built in September 2021 and has PHP 7.3.30. `joomla:php8.4-fpm` is current.

## Limits

- Joomla, Backdrop and Monica want a database before they start, so only their web server was started.
- YOURLS didn't answer on the port the script used, so it isn't counted.
- `virtual-calls.txt` lists code that looks like a `virtual()` call, in the web folder only. In phpMyAdmin it's a wrapper
  function in a library, in MediaWiki only comments. PostfixAdmin and Monica keep most of their code outside that folder.
- No plugins, themes or extra apps. Other tags, Alpine variants and other people's images can differ.
- For `joomla:fpm` the one-line check prints an error into `results.tsv`: PHP 7.3 has no such function in that image.

Two earlier runs don't count: [50252326025](https://github.com/Abhimanyu9988/showmerit/actions/runs/50252326025) couldn't read
the installed Nextcloud, and [50254302646](https://github.com/Abhimanyu9988/showmerit/actions/runs/50254302646) stopped on a script error.
