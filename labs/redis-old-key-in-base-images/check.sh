#!/usr/bin/env bash
# Redis changed the key that signs packages.redis.io on 16 December 2026. Which published images still have Redis's package
# address with the OLD key inside, so that "FROM <image>" plus "apt-get update" stops? And which two-line fix works?
# Docker on Linux, no cloud, $0. Nothing is started from the images except sh, ls, grep and apt.
set -uo pipefail
cd "$(dirname "$0")"; OUT=${OUT:-evidence/local}; mkdir -p "$OUT"; OUT=$(realpath "$OUT"); W=$(mktemp -d); mkdir -p "$W/b"; T="$OUT/results.tsv"
OLD=54318FA4052D1E61A6B6F7BB5F4349D6BF53AA0C
printf 'image\tcase\texit\twhat it said\n' > "$T"
row() { printf '%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$(tr '\t\n' '  ' <<<"$4" | sed 's/  */ /g' | cut -c1-400)" | tee -a "$T"; }
last() { grep -aE 'NO_PUBKEY|Missing key|not signed|did not complete|^E:|ERROR:|jq-[0-9]' "$1" | sed -E 's/^#[0-9]+ [0-9.]+ //' | sort -u | head -4; }
date -u +%FT%TZ | tee "$OUT/date.txt"; docker --version | tee -a "$OUT/date.txt"

IMAGES="ubuntu:26.04 cloudron/base:6.0.2 cloudron/base:6.0.1 cloudron/base:5.0.0 cloudron/base:4.2.0
unclecode/crawl4ai:latest baserow/baserow:latest lowcoderorg/lowcoder-ce:latest
roboflow/roboflow-inference-server-cpu:latest argilla/argilla-hf-spaces:latest"

for i in $IMAGES; do
  n=$(tr '/:' '--' <<<"$i"); echo "::group::$i"
  timeout 400 docker pull -q "$i" > "$W/p" 2>&1 || { row "$i" "pull" - "can't be pulled: $(tail -1 "$W/p")"; echo "::endgroup::"; continue; }
  row "$i" "image" - "built $(docker image inspect -f '{{.Created}} {{index .RepoDigests 0}} user={{.Config.User}}' "$i")"
  sh_() { docker run --rm -u 0 --entrypoint sh "$i" -c "$1"; }
  sh_ 'cat /etc/os-release | grep PRETTY; ls -l /etc/apt/sources.list.d; grep -rHs redis.io /etc/apt/sources.list /etc/apt/sources.list.d; command -v gpg curl wget' > "$OUT/$n-sources.txt" 2>&1
  file=$(sh_ 'grep -rls packages.redis.io /etc/apt/sources.list /etc/apt/sources.list.d 2>/dev/null' | head -1)
  key=$(sh_ "sed -nE 's/.*signed-by=([^] ]+).*/\1/Ip; s/^Signed-By: *(.+)/\1/Ip' $file /dev/null" 2>/dev/null | head -1)
  row "$i" "Redis's package address in it" "$([ -n "$file" ] && echo yes || echo no)" "${file:-none} key file: ${key:-none}"
  if [ -n "$key" ]; then
    c=$(docker create "$i"); rm -f "$W/key"; docker cp -L "$c:$key" "$W/key" >/dev/null 2>&1; docker rm "$c" >/dev/null
    fpr=$(gpg --show-keys --with-colons "$W/key" 2>/dev/null | awk -F: '/^fpr/{print $10}' | xargs)
    row "$i" "key inside it" "$(grep -q $OLD <<<"$fpr" && echo old || echo not-old)" "$fpr"
  fi
  build() { # name, then the Dockerfile lines after FROM
    d="$W/b"; rm -rf "$d"; mkdir -p "$d"; { echo "FROM $i"; echo "USER root"; printf '%b\n' "$2"; } > "$d/Dockerfile"; cp "$d/Dockerfile" "$OUT/$n-$1.Dockerfile"
    timeout 300 docker build --no-cache --progress=plain "$d" > "$W/log" 2>&1; e=$?; tail -c 2500 "$W/log" > "$OUT/$n-$1.txt"; row "$i" "docker build: $1" $e "$(last "$W/log")"; }
  if sh_ 'command -v apt-get' >/dev/null 2>&1; then
    build plain 'RUN apt-get update && apt-get install -y jq && jq --version'
    if [ -n "$file" ]; then
      build remove-redis-source "RUN rm $file && apt-get update && apt-get install -y jq && jq --version"
      [ -z "$key" ] || build new-key "ADD https://packages.redis.io/keys/deb /tmp/redis.asc\nRUN gpg --dearmor --yes -o $key /tmp/redis.asc && chmod 644 $key && apt-get update && apt-get install -y jq && jq --version && apt-cache policy redis-tools | grep -m1 Candidate"
    fi
    # why does "plain" stop in one image and only warn in another? Look at the package lists left in the image, then take them away.
    if [ -n "$file" ]; then
      cand='apt-cache policy redis-server | sed -n "2,3p" | xargs'
      r=$(sh_ 'ls /var/lib/apt/lists | grep -c redis'); row "$i" "Redis package lists left in the image" - "$r"
      sh_ "$cand; apt-get update >/tmp/u 2>&1; echo update-exit \$?; $cand" > "$OUT/$n-redis-versions.txt" 2>&1
      row "$i" "redis-server before and after a plain apt-get update" - "$(cat "$OUT/$n-redis-versions.txt")"
      sh_ 'rm -rf /var/lib/apt/lists/*; apt-get update' > "$OUT/$n-no-lists.txt" 2>&1; row "$i" "apt-get update after the lists are deleted" $? "$(last "$OUT/$n-no-lists.txt" | cut -c1-120)"
      sh_ 'apt-get -o APT::Update::Error-Mode=any update' > "$OUT/$n-error-any.txt" 2>&1; row "$i" "apt-get -o APT::Update::Error-Mode=any update" $? "$(last "$OUT/$n-error-any.txt" | cut -c1-120)"
    fi
  else row "$i" "apt-get" no "not a Debian or Ubuntu image"; fi
  docker image rm -f "$i" >/dev/null 2>&1; docker image prune -af >/dev/null 2>&1; docker builder prune -af >/dev/null 2>&1
  echo "::endgroup::"
done
# --- the article's own commands, typed the way they are printed there
for i in cloudron/base:6.0.2 unclecode/crawl4ai:latest baserow/baserow:latest ubuntu:26.04; do
  n=article-$(tr '/:' '--' <<<"$i"); echo "::group::article commands on $i"
  docker run --rm -u 0 --entrypoint apt-get "$i" -o APT::Update::Error-Mode=any update > "$OUT/$n-strict.txt" 2>&1; row "$i" "article: docker run ... apt-get -o APT::Update::Error-Mode=any update" $? "$(last "$OUT/$n-strict.txt" | cut -c1-120)"
  docker run --rm -u 0 --entrypoint grep "$i" -rs packages.redis.io /etc/apt > "$OUT/$n-grep.txt" 2>&1; row "$i" "article: grep for Redis's address in /etc/apt" $? "$(cat "$OUT/$n-grep.txt")"
  grep -q redis.io "$OUT/$n-grep.txt" || { echo "::endgroup::"; continue; }
  # what somebody sees who wants the newest Redis on top of the image and doesn't read the warnings
  printf 'FROM %s\nUSER root\nRUN apt-get update && apt-get install -y redis-server && redis-server --version\n' "$i" > "$W/b/Dockerfile"
  docker build --no-cache --progress=plain "$W/b" > "$OUT/$n-install-redis.txt" 2>&1; row "$i" "article: apt-get update && apt-get install -y redis-server" $? "$(grep -aE 'already the newest|Redis server v=|previous index files|not signed' "$OUT/$n-install-redis.txt" | sed -E 's/^#[0-9]+ [0-9.]+ //' | cut -c1-200 | sort -u)"
  printf 'FROM %s\nUSER root\nRUN rm /etc/apt/sources.list.d/redis.list\nRUN apt-get -o APT::Update::Error-Mode=any update\n' "$i" > "$W/b/Dockerfile"
  docker build --no-cache --progress=plain "$W/b" > "$OUT/$n-fix-remove.txt" 2>&1; row "$i" "article: fix, take the Redis list out" $? "$(last "$OUT/$n-fix-remove.txt")"
  printf 'FROM %s\nUSER root\nADD https://packages.redis.io/keys/deb /tmp/redis.asc\nRUN gpg --dearmor --yes -o /usr/share/keyrings/redis-archive-keyring.gpg /tmp/redis.asc && chmod 644 /usr/share/keyrings/redis-archive-keyring.gpg\nRUN apt-get -o APT::Update::Error-Mode=any update && apt-get install -y redis-server && redis-server --version\n' "$i" > "$W/b/Dockerfile"
  docker build --no-cache --progress=plain "$W/b" > "$OUT/$n-fix-new-key.txt" 2>&1; row "$i" "article: fix, new key, then install redis-server" $? "$(grep -aE 'Redis server v=|not signed|gpg:|not found' "$OUT/$n-fix-new-key.txt" | sed -E 's/^#[0-9]+ [0-9.]+ //' | cut -c1-200 | sort -u)"
  docker image rm -f "$i" >/dev/null 2>&1; docker builder prune -af >/dev/null 2>&1; echo "::endgroup::"
done
echo; cat "$T"
