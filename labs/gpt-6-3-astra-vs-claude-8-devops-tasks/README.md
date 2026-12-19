# GPT-6.3 Astra vs Claude: the same 8 DevOps tasks

Asks GPT-6.3 Astra, Claude Fable 5.2, Opus 5.5, Sonnet 5.5 and Haiku 5.5 the same 8 everyday DevOps tasks, once each per run, and
checks every answer with code, not with a model. The tasks, prompts and checks are the ones of
[our Claude test of December 2026](../claude-fable-5-2-vs-opus-sonnet-haiku-8-devops-tasks/), unchanged.

## Results, 19 Dec 2026

Two runs on two separate GitHub runners, `evidence/run1` and `evidence/run2`
([the workflow run](https://github.com/Abhimanyu9988/Abhimanyu9988.github.io/actions/runs/50543759632)).
`run1` is the job "run (2)" there, and `run2` is the job "run (1)". All five models got 8 of 8 in both runs.

| Model | List price, in / out per million tokens | Cost of all 8, run 1 / run 2 | Output tokens, run 1 / run 2 | Sum of answer times, run 1 / run 2 |
| --- | --- | --- | --- | --- |
| GPT-6.3 Astra | $8 / $40 | $0.1214 / $0.1228 | 593 / 627 | 17.4 s / 20.9 s |
| Claude Fable 5.2 | $8 / $40 | $0.2586 / $0.2565 | 3,265 / 3,213 | 29.9 s / 29.7 s |
| Claude Opus 5.5 | $4 / $20 | $0.1348 / $0.1423 | 3,543 / 3,916 | 30.5 s / 34.4 s |
| Claude Sonnet 5.5 | $2 / $10 | $0.0636 / $0.0650 | 3,161 / 3,304 | 26.3 s / 27.7 s |
| Claude Haiku 5.5 | $0.10 / $0.50 | $0.0038 / $0.0037 | 4,383 / 4,272 | 18.7 s / 18.2 s |

Output tokens include each model's thinking, as billed. The same prompts count as 12,213 input tokens at OpenAI and 15,994
at Anthropic, and that is about 3 of the 14 cents between Astra and Fable in run 1. These are short jobs with one right
answer, so they don't show which model is better at long coding work.

## Run it

```bash
CLAUDE_LAB_API_KEY=... OPENAI_LAB_API_KEY=... bash check.sh   # keys with a spend limit
MOCK=1 bash check.sh                                          # no keys, no calls
```

Fair by design: every model gets the same prompt and the same output limit (16,000 tokens) and nothing else is set, so each
one thinks as much as its maker's default says. Answer time is measured around each call from a GitHub runner, network
included, and the table adds up the 8 calls. Cost is the usage each API reported times the list price.

The lab was written and run with Claude's help.
