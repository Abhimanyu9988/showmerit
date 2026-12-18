# The Redis signing key changed on 16 December 2026: what breaks, and does Redis's fix work?

`bash check.sh` sets up https://packages.redis.io with the old key and then with the new one, on Debian 12 and 13, Ubuntu 22.04, 24.04 and 26.04, and Rocky Linux 8, 9 and 10. It also looks for Redis's package
address in a few images. It runs the commands from Redis's own pages for [apt](https://redis.io/docs/latest/operate/oss_and_stack/install/install-stack/apt/) and
[rpm](https://redis.io/docs/latest/operate/oss_and_stack/install/install-stack/rpm/). Docker on Linux, no cloud, $0. It leaves stopped containers named `redis-key-*` behind.
