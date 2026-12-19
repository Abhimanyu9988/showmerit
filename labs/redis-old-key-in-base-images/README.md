# Which published Docker images still have Redis's old signing key inside, and what fixes a build on top of them?

Redis changed the key for packages.redis.io on 16 December 2026 ([its apt page](https://redis.io/docs/latest/operate/oss_and_stack/install/install-stack/apt/)). An image built before that can carry the package
address together with the old key. `bash check.sh` pulls each image, looks for both, and builds three small Dockerfiles on top: plain `apt-get update`, without the Redis source, and with the new key.
Docker on Linux (amd64), no cloud, $0. The applications in the images are never started.

## Result, 19 Dec 2026

Two separate GitHub runners, the same exit codes in all 87 rows ([run](https://github.com/Abhimanyu9988/showmerit/actions/runs/50435684695), `evidence/run1` and `evidence/run2`; digests are in `results.tsv`).

| Image | Key inside | `FROM` it, then `apt-get update` |
| --- | --- | --- |
| cloudron/base 6.0.2, 6.0.1, 5.0.0, 4.2.0 | old | stops, exit 100, `NO_PUBKEY 1DAFBC586C45B649` |
| lowcoderorg/lowcoder-ce:latest (built 14 Dec) | old | stops, the same error |
| argilla/argilla-hf-spaces:latest (built March 2025) | old | stops, the same error |
| unclecode/crawl4ai:latest (built 20 Nov) | old | **passes with a warning**, and Redis stays at 8.10.3 while 8.12.2 is out |
| baserow/baserow:latest (built 17 Dec) | new | works |
| roboflow/roboflow-inference-server-cpu:latest, ubuntu:26.04 | no Redis source | works |

- **Why one only warns:** the crawl4ai image still has Redis's package lists from its own build in `/var/lib/apt/lists`. apt then keeps the old list, prints a warning and exits 0. With the lists deleted the same image
  stops with exit 100. `apt-get -o APT::Update::Error-Mode=any update` makes it stop as well, without deleting anything.
- **Fix 1, when you don't install Redis packages:** `RUN rm /etc/apt/sources.list.d/redis.list` before the first `apt-get update`. Worked in all 7 images with the old key.
- **Fix 2, when you do:** put the new key in the file the source line names, before the first `apt-get update`. Worked in all 7, and apt then offers 8.12.2. It needs `gpg` in the image.

  ```dockerfile
  ADD https://packages.redis.io/keys/deb /tmp/redis.asc
  RUN gpg --dearmor --yes -o /usr/share/keyrings/redis-archive-keyring.gpg /tmp/redis.asc && chmod 644 /usr/share/keyrings/redis-archive-keyring.gpg
  ```

- The `new-key` row fails for Baserow, because that image has no `gpg`. It already has the new key, so it doesn't need the fix.
- Both projects' own fixes: [Lowcoder 2253](https://github.com/lowcoder-org/lowcoder/pull/2253) (merged 17 Dec, after the image above was built) and [Baserow 7233](https://github.com/baserow/baserow/pull/7233).

This is about builds that stop. It says nothing about the applications being unsafe. Not tested: arm64, other tags, other images, upgrading Redis inside a running container.
The first run, 50434546510, had two image names that don't exist and tooljet/tooljet-ce, whose build fails for another reason (old Debian packages answer 404).

## Second run, 19 Dec 2026, with the article's own commands

[Run 50440771702](https://github.com/Abhimanyu9988/showmerit/actions/runs/50440771702), two runners, the same exit codes in all 102 rows; the rows from the first run didn't change. `evidence/run1` and `evidence/run2` are from this run, copied from its log.

- crawl4ai, `apt-get update && apt-get install -y redis-server`: exit 0, `redis-server is already the newest version (6:8.10.3-1rl1~bookworm1)`, with the `NO_PUBKEY` warning a few lines above it. With the new key in place the same install gives 8.12.2.
- `docker run --rm -u 0 --entrypoint apt-get <image> -o APT::Update::Error-Mode=any update`: exit 100 for cloudron/base 6.0.2 and crawl4ai, exit 0 for baserow and ubuntu:26.04.
- Not tested: whether older apt versions (Ubuntu 20.04, Debian 11) know that option.
