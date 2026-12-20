# The ipeos/spip Docker image and PHP 8.4.29

For [ipeos-and-co/docker-spip issue 16](https://github.com/ipeos-and-co/docker-spip/issues/16): an association took its SPIP site offline because it couldn't tell whether the PHP fixes of 17 December 2026 concern it. The lab reads which PHP the image has, whether it meets the conditions of the five critical bugs as it comes, and moves a running site to PHP 8.4.29.

Versions and settings only, no exploit code. The steps the lab runs:

```bash
git clone https://github.com/ipeos-and-co/docker-spip
cd docker-spip
sed -i '1s/.*/FROM php:8.4.29-apache-trixie/' 4.4/Dockerfile
docker build -t spip:php-8.4.29 4.4
```

Then use `spip:php-8.4.29` as the image, with the same volumes. `bash check.sh` does all of it: Docker, git and curl, about 10 minutes. The results of both attempts are in the run's log.
