# LiteLLM proxy: CPU per request, 1.105.1 vs 1.114.2 (with Postgres and a virtual key)

Question: is the December fix release (1.114.2, newest on 21 Dec 2026) heavier per request than a version from before it,
when the proxy uses a database and a virtual key, the setup of [BerriAI/litellm#59919](https://github.com/BerriAI/litellm/issues/59919)?

How (`check.sh`): one machine, the pinned baseline image and the new image run in turns (A B B A A B), each round with a
fresh Postgres 17 database, one virtual key, the same local stub as the model, 25 requests a second, 600 measured after
150 to warm up, one worker, the container held to 2 CPUs. CPU is the container's own cgroup counter. `lab-docker.yml`
runs it on two separate runners: those are the two independent reproductions.

Earlier result without a database (one machine, not published): no difference. See team records.
Only ordinary use: start, make a key, send chat requests. Nothing here tries any security bug.

Results: `evidence/` once both runs are copied in.
