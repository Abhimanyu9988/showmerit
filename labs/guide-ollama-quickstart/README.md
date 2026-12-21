# Ollama Quickstart, Local route, followed exactly

Guide: https://docs.ollama.com/quickstart (source `docs/quickstart.mdx`, blob 6832519 on ollama/ollama main 8a71c43, read 21 Dec 2026; the live page said the same that day), with the Linux page's install command (`docs/linux.mdx`, blob 1560146). Copies in `guide-as-read/`.

Runs on a standard GitHub runner (Ubuntu 26.04.1, 4 CPUs, 16 GB, no GPU), twice: `lab-docker.yml` with `lab=guide-ollama-quickstart`.

## Result, 21 Dec 2026: works, all 9 steps, 2 of 2

Run: https://github.com/Abhimanyu9988/showmerit/actions/runs/50739963576 (evidence in `evidence/run1`, `evidence/run2`).
Ollama 0.40.25, gemma4:e2b (digest b37049369adf, 4.6B, Q4_K_M).

| Step | Guide says | Both attempts |
|---|---|---|
| 1 `curl -fsSL https://ollama.com/install.sh \| sh` | installs Ollama | exit 0 in 31 s and 58 s, service running, CPU-only warning |
| 2 `ollama` | follow the setup prompts | shows "Welcome to Ollama! ... Press Enter to continue"; we stopped there (looked at only) |
| 3 server check | start `ollama serve` if not running | already running ("Ollama is running") |
| 4 `ollama pull gemma4:e2b` | "about 7.2 GB" | **4.59 GB** (4,587,156,505 bytes) in 22 s and 17 s |
| 5 Ollama API `/api/chat` | answer in `message.content` | yes, 4-5 s including a 3.6 s model load |
| 6 OpenAI Chat Completions | answer in `choices[0].message.content` | yes, 0-2 s |
| 7 OpenAI Responses | `output_text` blocks inside `output` | yes, 1 s (our summary line says "ERROR: None" because the reply has `"error": null`; the answer is there, see `reply-responses.json`) |
| 8 Anthropic Messages | text blocks in `content` | yes, 1 s |
| 9 `ollama run gemma4:e2b`, then `/bye` | a chat starts; `/bye` leaves | yes, exit 0 |

The one thing to know: on Linux the download was 4.6 GB, not "about 7.2 GB". Not counted as Broke: the model's library page lists a 4.6 GB llama.cpp build (the one we got) and a 7.5 GB one (likely the Mac MLX build, not tested), and the note covers every platform. On a 4-CPU runner with no GPU, answers to the page's example came in about a second.

Not run: the Cloud tab (needs a sign-in and an API key), desktop apps (macOS), `ollama launch` for coding agents, the setup prompts of `ollama`, the 8 GB VRAM advice.
