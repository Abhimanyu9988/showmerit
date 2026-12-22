---
title: "Drupal Docker Image Didn't Update a Whole Web Root Volume"
description: 'With all of /var/www/html in a Docker volume, a site on the 11.5.1 Drupal image ran the old code while Composer said it was updated. How to check and fix it.'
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

I kept all of `/var/www/html` in a Docker volume on a test site with the official `drupal` image. After I switched it from the 11.5.0 image to 11.5.1 because of the [JSON:API bug](https://www.drupal.org/sa-core-2026-020) (CVE-2026-154269), Drupal itself still reported 11.5.0. The layout from the example on Docker Hub, with only `sites`, `modules`, `themes` and `profiles` in volumes, updated by itself with the new image.

| step | drupal in the code | composer show | composer audit names the CVE | edit in .htaccess |
|---|---|---|---|---|
| old image | 11.5.0 | 11.5.0 | yes | there |
| new image | 11.5.0 | 11.5.1 | no | there |
| after the repair | 11.5.1 | 11.5.1 | no | gone |

`composer show drupal/core` was on 11.5.1 as soon as the new image was up, and `composer audit` didn't name the bug anymore. Composer's own files are outside the volume, so they came with the new image, while Drupal's code stayed in the volume. Go by the code. In this image `/var/www/html` is `/opt/drupal/web`, so you can check your own site with this:

```bash
docker compose exec drupal php -r 'include "/opt/drupal/web/core/lib/Drupal.php"; echo Drupal::VERSION;'
```

The lab script adds `-T` after `exec` because it runs without a terminal. Typed in your own shell, you don't need it.

I tried it on 10.6, 11.4 and 12.0 too, each time with all of `/var/www/html` in a Docker volume, and Drupal stayed on the old version while `composer show` had the new one. With all of `/opt/drupal` in the volume instead, on the same 11.5.0 to 11.5.1 switch, the code stayed old as well, but there `composer audit` did name the bug. The version pairs are on the [lab page](https://github.com/Abhimanyu9988/showmerit/tree/main/labs/drupal-json-api-docker-image-check).

[Drupal's advisory](https://www.drupal.org/sa-core-2026-020) says the bug is already being exploited. It's fixed in 12.0.1, 11.5.1, 11.4.15 and 10.6.24. There's nothing for 11.0 to 11.3, and 10.5 gets no fix either. The bug is only in the JSON:API module. A normal install with standard, minimal or demo_umami left it off, but other modules can turn it on, so if you don't use it, check that it's off.

What got it to 11.5.1 is the last line below. Make a backup of the site before you run it. It deletes Drupal's `core` folder and downloads it again, and it overwrites `.htaccess` and `robots.txt` with Drupal's own, so a line you added to them is gone. The first two lines save a copy of yours. That doesn't stop the overwrite, it only lets you put your lines back afterwards.

```bash
docker compose cp drupal:/opt/drupal/web/.htaccess old.htaccess
docker compose cp drupal:/opt/drupal/web/robots.txt old.robots.txt
docker compose exec -e COMPOSER_ALLOW_SUPERUSER=1 -w /opt/drupal drupal composer reinstall drupal/core
```

Then run the version check again. On the test site it said 11.5.1.

My own module folder, an uploaded file and `settings.php` were still there after that, but this was only an empty test site. I didn't try it with real content or contributed modules, and I didn't run the database updates.

On a real site, also check Drupal's status report page for pending database updates after the reinstall; I didn't test that. In the lab, a site laid out like Docker Hub's example, with only `sites`, `modules`, `themes` and `profiles` in volumes, went from 11.5.0 to 11.5.1 by itself when I switched images. That was the only switch I tested with that layout.

[What I ran](https://github.com/Abhimanyu9988/showmerit/tree/main/labs/drupal-json-api-docker-image-check)
