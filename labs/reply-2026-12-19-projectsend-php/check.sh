#!/usr/bin/env bash
# First look at ProjectSend's own Docker image: which PHP is in it, how it is built. Reads only.
set -uo pipefail
cd "$(dirname "$0")"; OUT=${OUT:-evidence/local}; mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd); exec > >(tee "$OUT/run.log") 2>&1
I=projectsend/projectsend:latest; docker pull -q $I; docker image inspect -f '{{index .RepoDigests 0}} {{.Created}} {{json .Config.Labels}} {{json .Config.Env}} {{json .Config.Entrypoint}} {{json .Config.Cmd}} {{json .Config.ExposedPorts}} {{json .Config.Volumes}}' $I
docker run --rm --entrypoint sh $I -c 'cat /etc/alpine-release; php -v; php-fpm -v|head -1; php -m | paste -sd,; ls /usr/local/etc/php/conf.d; grep -rhE "^ *opcache" /usr/local/etc/php; ls -la | head -40; grep -rn "version" config/projectsend.php | head'
curl -s 'https://hub.docker.com/v2/repositories/projectsend/projectsend/tags?page_size=25' | python3 -c 'import json,sys
for t in json.load(sys.stdin)["results"]: print(t["name"],t["last_updated"],t.get("digest"),[i["architecture"] for i in t["images"]])'
for t in 8.4-fpm-alpine 8.4.29-fpm-alpine 8.4.28-fpm-alpine; do docker pull -q php:$t >/dev/null && docker run --rm php:$t sh -c 'echo "'$t' $(php -r "echo PHP_VERSION;") alpine $(cat /etc/alpine-release)"'; done
git clone -q --depth 1 https://github.com/projectsend/projectsend src; cd src; git log -1 --format='%h %ad %s'; ls; ls docker/production
for f in docker/production/Dockerfile docker/production/compose.example.yaml docker/production/entrypoint.sh; do echo "##### $f"; cat $f; done
