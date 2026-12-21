# Ollama Quickstart, Local route, followed exactly

Guide: https://docs.ollama.com/quickstart (source `docs/quickstart.mdx`, blob 6832519 on ollama/ollama main 8a71c43, read 21 Dec 2026), with the Linux page's install command (`docs/linux.mdx`, blob 1560146). Copies in `guide-as-read/`.

Runs on a standard GitHub runner (4 CPUs, 16 GB, no GPU), twice: `lab-docker.yml` with `lab=guide-ollama-quickstart`.
Covers: install, the first screen of `ollama`, the server check, `ollama pull gemma4:e2b`, the four local requests (Ollama API, OpenAI Chat Completions, OpenAI Responses, Anthropic Messages) and `ollama run gemma4:e2b` with `/bye`.
Not run: the Cloud tab (needs sign-in and an API key), desktop apps (macOS only), `ollama launch` for coding agents.

Result: see `evidence/` once the run is in.
