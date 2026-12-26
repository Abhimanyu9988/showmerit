# LiteLLM proxy retest: CPU per request, 1.105.1 vs 1.114.2 vs 1.115.1 (with Postgres and a virtual key)

Question: our lab of 21 Dec 2026 (`labs/litellm-cpu-1-105-1-vs-1-114-2`, run 50829737428) saw about 1.4x the CPU per
request on 1.114.2 compared with 1.105.1, the setup of [BerriAI/litellm#59919](https://github.com/BerriAI/litellm/issues/59919).
Is it still there on 1.115.1, the newest release (25 Dec 2026)?

How (`check.sh`): the same lab, with the 1.105.1 and 1.114.2 images pinned to the digests of the 21 Dec run and the same
Postgres 17 image. One machine, the three versions in turns (base prev new new prev base base prev new), each round with
a fresh database, one virtual key, the same local stub as the model, 25 requests a second, 600 measured after 150 to warm
up, one worker, the container held to 2 CPUs. CPU is the container's own cgroup counter. `lab-docker.yml` runs it on two
separate runners: those are the two independent reproductions.

Only ordinary use: start, make a key, send chat requests. Nothing here tries any security bug.

Results: in the two runs' logs and artifacts.
