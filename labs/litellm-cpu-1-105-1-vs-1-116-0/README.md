# LiteLLM proxy retest: CPU per request, 1.105.1 vs 1.115.1 vs 1.116.0 (with Postgres and a virtual key)

Question: our labs of 21 and 26 Dec 2026 (`labs/litellm-cpu-1-105-1-vs-1-114-2`, `labs/litellm-cpu-1-105-1-vs-1-115-1`,
runs 50829737428 and 51905801349) saw about 1.4x to 1.5x the CPU per request on 1.114.2 and 1.115.1 compared with
1.105.1, the setup of [BerriAI/litellm#59919](https://github.com/BerriAI/litellm/issues/59919).
Is it still there on 1.116.0, the newest release (PyPI 29 Dec 2026, 23:56 UTC)?

How (`check.sh`): the same lab as on 26 Dec, unchanged except the images. 1.105.1 and Postgres 17 pinned to the same
digests as before, 1.115.1 pinned to the digest the 26 Dec runs pulled, 1.116.0 pinned to the digest ghcr.io served for
`v1.116.0` on 30 Dec. One machine, the three versions in turns (base prev new new prev base base prev new), each round
with a fresh database, one virtual key, the same local stub as the model, 25 requests a second, 600 measured after 150
to warm up, one worker, the container held to 2 CPUs. CPU is the container's own cgroup counter. `lab-docker.yml` runs
it on two separate runners: those are the two independent reproductions.

Only ordinary use: start, make a key, send chat requests. Nothing here tries any security bug.

Results: in the two runs' logs and artifacts.
