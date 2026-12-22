# The old LiteLLM image names still give 1.110.4

LiteLLM published fixes for five security advisories in its proxy on 18 December 2026 (1.108.33, 1.112.9, 1.113.7, 1.114.1). Since v1.111.0 (25 November) it publishes one image: [no more `litellm-database` or `litellm-non_root`](https://docs.litellm.ai/release_notes/v1.111.0/v1-111-0). The old names are still there to pull.

Run on 19 December 2026, 14:26 to 14:35 UTC, on two machines, same results: https://github.com/Abhimanyu9988/showmerit/actions/runs/50498709738

| What you ask for | What you get |
|---|---|
| `litellm-database:latest` and `:main-stable` | 1.110.4, built 25 November, in the affected range |
| `litellm-non_root:latest` and `:main-stable` | 1.110.4, the same |
| Helm chart `oci://ghcr.io/berriai/litellm-helm` | chart 1.110.4 with image 1.110.4 |
| `litellm:latest` and `:main-stable` | 1.114.2, fixed |
| Helm chart `oci://ghcr.io/berriai/litellm/chart/litellm` | chart 1.114.2 |

The two old image names give the same on ghcr.io, docker.litellm.ai and Docker Hub. `docker pull` on the old name says `Image is up to date`.

**The way out we tested:** start the old image with PostgreSQL 17, make a key, stop it, start `ghcr.io/berriai/litellm:v1.114.2` on the same database with the same master key and salt key. It started, and the old key still worked. The new image runs as user 65532. `litellm-database` ran as root and `litellm-non_root` as 65534, so check mounted files and `runAsUser`.

Not tested: a big or busy database, going back to 1.110.4 afterwards, moving from the old chart to the new one, ARM, and whether any of the bugs works. This lab reads versions and starts our own containers, nothing else.

Run it: `bash check.sh` (Docker, Helm and Python 3). The log of both runs is in `evidence/2026-12-19`.
