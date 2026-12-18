# The Redis signing key changed on 16 December 2026: what breaks, and does Redis's fix work?

`bash check.sh` sets up https://packages.redis.io with the old key and then with the new one, on Debian 12 and 13, Ubuntu 22.04, 24.04 and 26.04, and Rocky Linux 8, 9 and 10. It also looks for Redis's package
address in a few images. It runs the commands from Redis's own pages for [apt](https://redis.io/docs/latest/operate/oss_and_stack/install/install-stack/apt/) and
[rpm](https://redis.io/docs/latest/operate/oss_and_stack/install/install-stack/rpm/). Docker on Linux, no cloud, $0. It leaves stopped containers named `redis-key-*` behind.

## Result, 18 Dec 2026

Two separate GitHub runners, the same 80 rows on both except for timings and one IP address ([run](https://github.com/Abhimanyu9988/showmerit/actions/runs/50373193682), `evidence/run1` and `evidence/run2`).

| Situation | Debian 12, 13, Ubuntu 22.04, 24.04, 26.04 | Rocky 9, 10 | Rocky 8, Alma 8 |
| --- | --- | --- | --- |
| Old instructions on a clean system | The old address `packages.redis.io/gpg` answers 403, so `gpg` says `no valid OpenPGP data found`, exit 2 | `Status code: 403`, exit 1 | no error, but Redis 5.0.3 (Alma 8 not tested) |
| Old key already there | `apt-get update` exit 100: `NO_PUBKEY 1DAFBC586C45B649`, on Debian 13 `Missing key 7D18B311...` | `not correct for this package`, `GPG check FAILED`, exit 1 | no error, but Redis 5.0.3 (Alma 8 not tested) |
| Another package (`jq`) with the old key still there | installs | installs | installs (Alma 8 not tested) |
| Redis's new instructions | Redis 8.12.2 | Redis 8.12.2 | **no error, but Redis 5.0.3** |
| Redis's new instructions, with `dnf module disable -y redis` first | | | Redis 8.12.2 |

- **Rocky and Alma 8:** their own repository has Redis 5 as the default module stream, and dnf then hides the newer package from packages.redis.io. Nothing warns you. Look at `redis-server --version`. This has
  nothing to do with the new key, but it hides the key problem: with the module off and the old key, the install fails there as well.
- A Docker build stops in both cases, with a different message: a key in an earlier layer gives `is not signed`, a fetch from the old address gives the 403 and `no valid OpenPGP data found`.
- The new instructions replace the keyring file they name. An old key in `/etc/apt/trusted.gpg.d/` stays trusted and gives no error. Redis's own search loop finds it.
- The official `redis` images (latest, 8, 7, alpine) don't have Redis's package address in them.

Not tested: servers that already run Redis and upgrade it, arm64, Red Hat itself, CentOS Stream. Redis says no software was modified; this lab doesn't look at that.
