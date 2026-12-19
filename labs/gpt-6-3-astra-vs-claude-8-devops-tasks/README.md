# GPT-6.3 Astra vs Claude: the same 8 DevOps tasks

Asks GPT-6.3 Astra, Claude Fable 5.2, Opus 5.5, Sonnet 5.5 and Haiku 5.5 the same 8 everyday DevOps tasks, once each per run, and
checks every answer with code, not with a model. The tasks, prompts and checks are the ones of
[our Claude test of December 2026](../claude-fable-5-2-vs-opus-sonnet-haiku-8-devops-tasks/), unchanged.

**No results yet.** Only `MOCK=1` has been run: it proves the checks with canned answers and calls no model.

```bash
CLAUDE_LAB_API_KEY=... OPENAI_LAB_API_KEY=... bash check.sh   # keys with a spend limit
MOCK=1 bash check.sh                                          # no keys, no calls
```

Fair by design: every model gets the same prompt and the same output limit (16,000 tokens) and nothing else is set, so each
one thinks as much as its maker's default says. Speed is the time one call took from a GitHub runner, so it includes the
network. Cost is the usage each API reported times the list price.
