# Drupal JSON:API fix (SA-CORE-2026-020): which official Docker images have it?

`bash check.sh` reads the Drupal version in the official image tags, installs a throwaway site from them, says whether the
JSON:API module is on, and compares ways of updating a container. Versions, settings and normal page calls only; nothing
here triggers the bug. Docker only, no account, $0. About 10 minutes.

Result of 19 December 2026, two separate runners, every row the same (evidence/2026-12-19):
https://github.com/Abhimanyu9988/showmerit/actions/runs/50422605586
The day before, `drupal:10` still had 10.6.23; everything else was the same:
https://github.com/Abhimanyu9988/showmerit/actions/runs/50379092017

**Affected, from Drupal's own entry in `composer audit`:** below 10.6.24, 11.0.0 to 11.4.14, 11.5.0 and 12.0.0, and only
sites with the JSON:API module on.

| Image | Drupal in it | |
|---|---|---|
| `drupal:latest`, `12`, `12.0` | 12.0.1 | fixed |
| `drupal:11`, `11.5` | 11.5.1 | fixed |
| `drupal:11.4` | 11.4.15 | fixed |
| `drupal:11.3`, `11.2` | 11.3.23, 11.2.14 | affected, these branches get no fix |
| `drupal:10`, `10.6`, `10.6.24` (also `10-fpm`, `10-fpm-alpine`, `10-apache`) | 10.6.24 | fixed, since the rebuild of 18 December, 23:03 UTC |

**Is the module on?** Not after a normal install: off in `standard`, `minimal` and `demo_umami` on 12.0, 11.5, 11.4 and 10.6.
`/jsonapi` answered 404, 200 once the module was on, and 404 again after uninstalling it. Other modules can switch it on.

**Does a new image update the site?** 11.5.0 first, then the same Compose file with 11.5.1:

| Kept in a volume | Drupal after the new image | Composer says | `composer audit` names the CVE | What then updated it |
|---|---|---|---|---|
| nothing | 11.5.1 | 11.5.1 | no | |
| modules, profiles, themes, sites (Docker Hub's example) | 11.5.1 | 11.5.1 | no | |
| `/var/www/html/sites` | 11.5.1 | 11.5.1 | no | |
| `/var/www/html` | **11.5.0** | **11.5.1** | **no** | `composer reinstall drupal/core` |
| `/opt/drupal` | **11.5.0** | 11.5.0 | yes | `composer update 'drupal/core-*' --with-all-dependencies` |

With `/var/www/html` in a volume the old code keeps running while Composer reports the new version. Read the version
from the code itself: `docker exec <container> php -r 'include "/opt/drupal/web/core/lib/Drupal.php"; echo Drupal::VERSION;'`

**What does the repair keep?** A `standard` site with all of `/var/www/html` in a volume, then the fixed image, then
`composer reinstall drupal/core`. The same for 10.6.23 to 10.6.24, 11.4.14 to 11.4.15, 11.5.0 to 11.5.1 and 12.0.0 to 12.0.1:

| | after the repair |
|---|---|
| Drupal's code | the fixed version, also after the container was made again |
| own module folder, uploaded file, `settings.php` | still there, unchanged |
| an edit in `.htaccess` or `robots.txt` | gone, Composer puts Drupal's own file back |
| the start page | same answer as before |

The repair deletes `web/core` and downloads it again. `article-commands.tsv` has the commands as the article prints them.

**Composer inside an image (19 December):** `composer update 'drupal/core-*' --with-all-dependencies --no-interaction` gave 10.6.24 in
10.6.23. The same command gave 12.0.1 in 12.0.0, and 11.5.1 in 11.5.0 and 11.4.14. In `drupal:11.3` it stopped until
`composer config --no-plugins allow-plugins.symfony/runtime true` was run first; then 11.5.1.

**Rerun of 22 December 2026** (run 50975521730, two separate runners, every row the same, `evidence/2026-12-22`):
`article-commands`, `container-updates`, `default-modules` and `repair-keeps` are unchanged. `images` has the same versions
per tag; the other fixed tags were rebuilt on 19 December between 03:26 and 03:30 UTC (new digests), and the three
`fpm-alpine` tags and the older version tags kept the digests they had on 19 December. One change: `composer update 'drupal/core-*'`
in 10.6.23 now stops at 10.6.23 (exit 2), because Composer won't load the 10.6 releases, 10.6.24 included, while Packagist
lists advisory PKSA-jny8-frgs-hf8q for them. So the derived `my-drupal:10` image wasn't built, and its row in `drupal-10.tsv`
is look-by-hand (HTTP 000). The article's repair, `composer reinstall drupal/core`, still took 10.6.23 to 10.6.24.

Not tested: a site with content, contributed modules, the database update after it (`drush updatedb`), Drupal CMS, or
arm64. Back up first. Run 50377324144 had a script mistake and run 50378263014 lost one runner's network: don't link them.
