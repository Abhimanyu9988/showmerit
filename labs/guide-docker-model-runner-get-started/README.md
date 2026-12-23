# Docker Model Runner: Get started with DMR, followed exactly

Guide: https://docs.docker.com/ai/model-runner/get-started/ (source `content/manuals/ai/model-runner/get-started.md`, blob 6adc84f on docker/docs main 4649f6e, 21 Dec 2026; read 23 Dec 2026). Copy in `guide-as-read/`.

Route: Docker Engine, Ubuntu/Debian tab, and the "From the Docker CLI" tabs. Runs on a standard GitHub runner, twice: `lab-docker.yml` with `lab=guide-docker-model-runner-get-started`.

Not run: Docker Desktop tabs, the RPM tab, `docker model push` and `docker model package --push` (need a Docker Hub account), the 4.4 GB Mistral download.

## Result, 23 Dec 2026: works, all 9 steps we could run, 2 of 2

Run: https://github.com/Abhimanyu9988/showmerit/actions/runs/51260351417 (both attempts; evidence in `evidence/run1`, `evidence/run2`).
Ubuntu 26.04.1, 4 CPUs, 15 GB, no GPU; Docker 29.4.2 (docker-ce); docker-model-plugin 1.2.10; runner image docker/model-runner:latest.

| Step | Guide says | Both attempts |
|---|---|---|
| 1 `sudo apt-get update` + `sudo apt-get install docker-model-plugin` | installs the package | On this runner: "no installation candidate" (2 of 2). The runner's Docker came from Docker's packages, but its image leaves no Docker apt source behind. After adding Docker's apt repository from the linked Engine install page [ours], it installed 1.2.10 (2 of 2). Runner condition, not the guide. |
| 2 `docker model version` | test the installation | exit 0, client v1.2.10; server "(not reachable)" because the runner isn't started yet |
| 3 `docker model run ai/smollm2` | test the installation | pulls docker/model-runner, starts it, pulls the model, opens a chat in 16-21 s; answered our "Say hello in one sentence." ("Hello!", "Hello, world!"); `/bye` exits 0. Our summary line says `answer: ''`: our parser missed the answer because the terminal wrapped our typed text; the answer is in `model-run-interactive.txt`. |
| 4 TCP note | "enabled by default for Docker Engine on port 12434" | yes: `GET /` says "Docker Model Runner is running", `/engines/v1/models` lists smollm2 |
| 5 `docker model uninstall-runner --images && docker model install-runner` | models kept, only runner images removed | yes: smollm2 still listed after, runner image pulled again, exit 0 in 15-21 s |
| 6 `docker model pull ai/smollm2:360M-Q4_K_M` and `... hf.co/bartowski/Llama-3.2-1B-Instruct-GGUF` | pulled and cached | yes (cached in 2 s; Hugging Face model 762.81 MiB in 4-8 s) |
| 7 `docker model run <model> "<prompt>"` [prompt ours] | runs the model | both models answered in 1-5 s |
| 8 `docker model tag ai/smollm2 myorg/smollm2` | tags under a new name | yes, listed in `docker model ls` |
| 9 `docker model logs` | displays the logs | yes, 98 lines, exit 0 |

To know: the Hugging Face pull's progress line counts past the total, ending "Downloaded 1.62GB of 807.69MB" (2 of 2); the pull itself succeeds and the model is 762.81 MiB. Display only.

Not run: Docker Desktop tabs, the RPM tab, `docker model push` and `docker model package --push` (need a Docker Hub account), the 4.4 GB Mistral download, Compose model configuration (a link only).
