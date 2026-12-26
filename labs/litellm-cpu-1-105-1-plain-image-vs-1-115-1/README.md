# LiteLLM proxy: is the CPU gap the image or the code? Plain 1.105.1 image vs database 1.105.1 image vs 1.115.1

Question: our labs of 21 Dec (`labs/litellm-cpu-1-105-1-vs-1-114-2`, run 50829737428) and 26 Dec
(`labs/litellm-cpu-1-105-1-vs-1-115-1`, run 51905801349) saw about 1.4x the CPU per request on the plain `litellm` image of
1.114.2 and 1.115.1 compared with the `litellm-database` image of 1.105.1. Both 1.105.1 images exist. Does the plain
`litellm:v1.105.1` image behave like the database one, so the gap comes from the code between releases, or not?

How (`check.sh`): the same lab as 26 Dec, with three images in turns (base plain new new plain base base plain new):
`litellm-database:v1.105.1` and Postgres 17 pinned to the digests of the 21 Dec run, `litellm:v1.115.1` pinned to the
digest of the 26 Dec run, `litellm:v1.105.1` by tag (its digest goes into setup.txt). Each round has a fresh database, one
virtual key, the same local stub as the model, 25 requests a second, 600 measured after 150 to warm up, one worker, the
container held to 2 CPUs. CPU is the container's own cgroup counter. `lab-docker.yml` runs it on two separate runners:
those are the two independent reproductions.

Only ordinary use: start, make a key, send chat requests. Nothing here tries any security bug.

Results: in the two runs' logs and artifacts.
