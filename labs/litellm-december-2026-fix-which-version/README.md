# Which LiteLLM do you really get after the fixes of 18 December 2026?

Fixed versions: 1.108.33, 1.112.9, 1.113.7, 1.114.1 and newer ([the finder's post](https://www.vero.security/blog/litellm-api-key-to-rce-on-every-coding-agent)). The five advisories are about the LiteLLM proxy, the server. A tool that only uses LiteLLM as a library isn't shown to be open to them.

Run on 19 December 2026, 13:58 to 14:23 UTC, on two machines, same results: https://github.com/Abhimanyu9988/showmerit/actions/runs/50495961836

- `pip install 'litellm[proxy]'` on its own: 1.114.2, fixed.
- 14 packages installed with their LiteLLM part: 8 bring an affected version (crewai, google-adk, instructor, aider-chat, pr-agent, mem0ai, camel-ai, openhands-ai), 6 a fixed one. For most of them LiteLLM is an optional extra, and a plain install doesn't bring it at all.
- Install crewai, google-adk or instructor with that extra into the environment of a fixed proxy, and pip takes LiteLLM back to 1.105.3, 1.106.2 or 1.106.6, exit 0, no conflict named. The proxy then doesn't start (`No module named 'orjson'`, see the other lab's run), so this one is hard to miss.
- Ask for both in one command and pip keeps the new LiteLLM but picks a much older crewai, google-adk or instructor. With aider-chat or camel-ai it picks an old LiteLLM instead.
- Images: see `labs/litellm-old-image-names-stay-on-1-110-4`.

Versions only: nothing here calls a LiteLLM server or tries a bug. Full table: `evidence/2026-12-19/run1/pip.tsv`.
