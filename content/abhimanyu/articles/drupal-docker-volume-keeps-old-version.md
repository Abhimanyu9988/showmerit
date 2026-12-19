---
title: "New Drupal Docker Image, Old Drupal Still Running"
description: 'With all of /var/www/html in a Docker volume, the fixed Drupal image keeps running the old code, and Composer says it was updated. How to check, and what updated it.'
date: '2026-12-22'
author: Abhimanyu Bajaj
tags:
- drupal
- docker
- security
- upgrades
lab_url: https://github.com/Abhimanyu9988/showmerit/tree/main/labs/drupal-json-api-docker-image-check
evidence_url: https://github.com/Abhimanyu9988/showmerit/tree/main/labs/drupal-json-api-docker-image-check/evidence/2026-12-19
laptop_text: Puts old and fixed Drupal images on the same volumes and reads the version from Drupal's own code, then repairs
  the one that stayed old. Versions and settings only, no exploit code. Free, no cloud account. Needs Docker and curl;
  took about 10 minutes on a GitHub runner.
---

This is for people who run the `drupal` image with the whole of `/var/www/html` in a volume and pulled the new one because of the [JSON:API bug](https://www.drupal.org/sa-core-2026-020), the one Drupal says is already being exploited. You're probably still on the old version. It's in the volume, so the one in the new image never gets used.

```bash
docker compose exec drupal php -r 'include "/opt/drupal/web/core/lib/Drupal.php"; echo Drupal::VERSION;'
```

I went from the 11.5.0 image to 11.5.1 and that still printed 11.5.0, and `composer show` said 11.5.1, so don't go by that.

You want 12.0.1, 11.5.1, 11.4.15 or 10.6.24 (nothing for 11.0 to 11.3). Or turn JSON:API off if you don't use it, the bug is only in there.

What got it updated is below. Make a backup first. The last line deletes Drupal's core folder and downloads it again, and it puts Drupal's own `.htaccess` and `robots.txt` back, so the first two lines keep a copy of yours.

```bash
docker compose cp drupal:/opt/drupal/web/.htaccess old.htaccess
docker compose cp drupal:/opt/drupal/web/robots.txt old.robots.txt
docker compose exec -e COMPOSER_ALLOW_SUPERUSER=1 -w /opt/drupal drupal composer reinstall drupal/core
```

Only tried on an empty test site, no database updates. Only `sites`, `modules`, `themes` and `profiles` in volumes is fine, that updated by itself.

[What I ran](https://github.com/Abhimanyu9988/showmerit/tree/main/labs/drupal-json-api-docker-image-check)
