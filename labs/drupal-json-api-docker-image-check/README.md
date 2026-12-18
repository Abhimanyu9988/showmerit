# Drupal JSON:API fix (SA-CORE-2026-020): which official Docker images have it?

`bash check.sh` reads the Drupal version in the official image tags, installs a throwaway site from them, says whether the
JSON:API module is on, and compares ways of updating a container. Versions, settings and normal page calls only; nothing
here triggers the bug. Docker only, no account, $0. About 10 minutes.

Result of 18 December 2026, two separate runners, every row the same:
https://github.com/Abhimanyu9988/showmerit/actions/runs/50379092017

**Affected, from Drupal's own entry in `composer audit`:** below 10.6.24, 11.0.0 to 11.4.14, 11.5.0 and 12.0.0, and only
sites with the JSON:API module on.

| Image | Drupal in it | |
|---|---|---|
| `drupal:latest`, `12`, `12.0` | 12.0.1 | fixed |
| `drupal:11`, `11.5` | 11.5.1 | fixed |
| `drupal:11.4` | 11.4.15 | fixed |
| `drupal:11.3`, `11.2` | 11.3.23, 11.2.14 | affected, these branches get no fix |
| `drupal:10`, `10.6` (also `10-fpm`, `10-fpm-alpine`, `10-apache`) | 10.6.23 | affected. Drupal released 10.6.24, but there is no image with it: Docker stopped building Drupal 10 on 11 December ([docker-library/drupal 315](https://github.com/docker-library/drupal/pull/315)) |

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

**Drupal 10:** this Dockerfile gave 10.6.24, and a new `standard` site on it answered 200:

    FROM drupal:10
    RUN composer update 'drupal/core-*' --with-all-dependencies --no-interaction

The same command gave 12.0.1 in 12.0.0, and 11.5.1 in 11.5.0 and 11.4.14. In `drupal:11.3` it stopped until
`composer config --no-plugins allow-plugins.symfony/runtime true` was run first; then 11.5.1.

Not tested: a site with content, contributed modules, the database update after it (`drush updatedb`), Drupal CMS, or
arm64. Back up first. Run 50377324144 had a script mistake and run 50378263014 lost one runner's network: don't link them.
