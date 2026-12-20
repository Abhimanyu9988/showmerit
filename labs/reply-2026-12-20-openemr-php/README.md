# OpenEMR 8.6.0 in Docker and PHP 8.5.14

For [openemr/openemr issue 16579](https://github.com/openemr/openemr/issues/16579): the 8.6.0 image is on Alpine 3.24 with PHP 8.5.13. Does moving their own Dockerfile to Alpine 3.25 give 8.5.14, on amd64 and on arm64, and does a running install keep its data?

Versions and settings only, no exploit code. `bash check.sh`: Docker, git and curl, about 20 minutes. The results of both attempts are in the run's log.
