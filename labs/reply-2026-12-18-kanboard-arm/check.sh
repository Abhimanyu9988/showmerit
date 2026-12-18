#!/usr/bin/env bash
# Which platforms get PHP 8.5.14 when Kanboard's own Dockerfile is built on Alpine 3.25. Versions only, no exploit code.
set -euo pipefail
cd "$(dirname "$0")"
OUT=${OUT:-evidence/local}; mkdir -p "$OUT"; OUT=$(cd "$OUT" && pwd)
TAG=${TAG:-v1.2.59}; IMG=kanboard/kanboard:$TAG; R=$OUT/results.tsv; W=$(mktemp -d); N=kbarm
: >"$R"; exec > >(tee "$OUT/run.log") 2>&1
date -u +"start %FT%TZ"
trap 'docker rm -fv $N >/dev/null 2>&1 || true' EXIT
row() { printf '%s\t%s\t%s\n' "$1" "$2" "$3" | tee -a "$R"; }
echo "== 1. $IMG as it comes"
docker pull -q "$IMG" >/dev/null
row "$TAG" php_cli "$(docker run --rm --entrypoint php "$IMG" -r 'echo PHP_VERSION;')"
echo "== 2. php85 in Alpine's index files, per processor type"
for v in v3.24 v3.25; do for a in x86_64 aarch64 armv7 armhf; do
  curl -fsS --retry 5 --retry-all-errors "https://dl-cdn.alpinelinux.org/alpine/$v/community/$a/APKINDEX.tar.gz" -o "$W/i.tgz"
  row "alpine $v $a" php85 "$(tar -xzOf "$W/i.tgz" APKINDEX 2>/dev/null | awk '/^P:php85$/{f=1} f&&/^V:/{print substr($0,3); exit}')"
done; done
echo "== 3. The Dockerfile of $TAG on alpine:3.25"
docker run --privileged --rm tonistiigi/binfmt --install arm64 >/dev/null 2>&1
git clone -q --depth 1 -b "$TAG" https://github.com/kanboard/kanboard "$W/src"
sed -i 's/^FROM alpine:3\.24$/FROM alpine:3.25/' "$W/src/Dockerfile"; grep -n '^FROM' "$W/src/Dockerfile"
for p in amd64 arm64; do
  if docker buildx build --load --no-cache --pull --platform linux/$p --build-arg VERSION="$TAG" -t $N-$p "$W/src" >"$W/b" 2>&1; then row "3.25 $p" build ok; else row "3.25 $p" build failed; tail -30 "$W/b"; continue; fi
  row "3.25 $p" machine "$(docker run --rm --platform linux/$p --entrypoint uname $N-$p -m)"
  row "3.25 $p" php_cli "$(docker run --rm --platform linux/$p --entrypoint php $N-$p -r 'echo PHP_VERSION;')"
  docker rm -fv $N >/dev/null 2>&1 || true
  docker run -d --name $N --platform linux/$p -p 127.0.0.1:8090:80 $N-$p >/dev/null
  c=000; for _ in $(seq 90); do c=$(curl -s -o /dev/null -w '%{http_code}' --max-time 5 http://127.0.0.1:8090/login || true); [ "$c" = 200 ] && break; sleep 1; done
  row "3.25 $p" login_page "$c"
done
rm -rf "$W" 2>/dev/null || true; date -u +"end %FT%TZ"; sha256sum "$R"
