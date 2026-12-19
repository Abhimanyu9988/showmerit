#!/usr/bin/env bash
set -uo pipefail
cd "$(dirname "$0")"; OUT=${OUT:-evidence/local}; mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd); exec > >(tee "$OUT/run.log") 2>&1
git ls-remote --tags https://github.com/projectsend/projectsend | tail -4
git clone -q --depth 1 https://github.com/projectsend/projectsend src; cd src
grep -vE '^ *#' docker/production/compose.example.yaml; grep -vE '^ *#' docker/production/entrypoint.sh; grep -vE '^ *#' docker/production/nginx.conf; cat docker/production/www-pool.conf | grep -v '^;'
docker run --rm --entrypoint sh projectsend/projectsend:2.10.0 -c 'ls -la storage; ls artisan app/Console/Commands' ; grep -rhoE "signature = '[^']*" app/Console | head -40
grep -nE "setup" routes/*.php | head -20
