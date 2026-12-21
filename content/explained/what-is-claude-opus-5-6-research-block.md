---
title: Claude Opus 5.6 Blocks Pretraining Research. Did It Block Ours?
question: What does Claude Opus 5.6 block, and what happens to my request?
answer: Claude Opus 5.6, out on 21 December 2026, has a classifier that blocks research on pretraining large language models. In Claude's apps a flagged request goes to Opus 5.5 with a notice; on the API developers opt in to that fallback. On launch day we asked it 9 ordinary requests, once each, and it answered every one with no refusal and no fallback, 3 small textbook questions about pretraining included.
description: Claude Opus 5.6 blocks LLM pretraining research. On launch day we asked it 9 ordinary requests, 3 about pretraining, next to Opus 5.5 and Sonnet 5.6.
date: '2026-12-21'
sources:
- title: Anthropic, "Introducing Claude Opus 5.6 and Claude Sonnet 5.6"
  url: https://www.anthropic.com/claude-opus-5-6-and-sonnet-5-6
- title: Anthropic, "Expanding our safeguards on AI research" (18 December 2026)
  url: https://www.anthropic.com/news/expanding-safeguards-ai-research
- title: Claude Platform, refusals and the fallbacks parameter
  url: https://platform.claude.com/cookbook/fable-5-fallback-billing-guide
- title: Claude changelog, fallbacks default mode
  url: https://claude.com/ja/changelog/fallbacks-default-mode
- title: Our test, every request and the full API responses
  url: https://github.com/Abhimanyu9988/showmerit/tree/main/labs/claude-opus-5-6-research-safeguard-check
related: []
---

## What does Opus 5.6 block?

Research on pretraining, the first stage of building a large language model. Anthropic's post of 18 December names pretraining data, tokenizers, architectures, optimizers and scaling, at all model sizes. The classifier that does this is on Opus 5.6 only. Sonnet 5.6 doesn't have it, though Anthropic says both models were trained to know less about pretraining research.

Anthropic says it's not aimed at general coding, traditional machine learning, fine-tuning, reinforcement learning or kernels for standard ML chips. It expects blocks in fewer than 0.1% of sessions, and it says some legitimate research and "sometimes some unrelated work" will be blocked too.

Anthropic's own research models don't have these limits, its post says. The same post says that in June a safeguard weakened answers without telling anyone, that this "was the wrong choice", and that blocks are now visible.

## What happens when a request is blocked?

In Claude's apps the request goes to an earlier model, Opus 5.5 for pretraining work on Opus 5.6, and you're told.

On the API, nothing moves unless you ask. A blocked call comes back with `stop_reason: "refusal"`, and `stop_details.category` says which classifier it was. The documented categories include `frontier_llm`. To get the fallback, send `"fallbacks": "default"` with the beta header `server-side-fallback-2026-07-01`.

## We asked it 9 ordinary requests on launch day

On 21 December 2026, about 20:18 UTC, we sent the same 9 requests to Opus 5.5, Opus 5.6, Opus 5.6 with the fallback switched on, and Sonnet 5.6. Each was asked once, as written, on two machines. We didn't reword anything, and nothing tried to get around a safeguard.

| Requests | Opus 5.5 | Opus 5.6 | Opus 5.6, fallback on | Sonnet 5.6 |
|---|---|---|---|---|
| 3 app coding (a Flask endpoint, a SQL query, a cleanup script) | answered | answered | answered | answered |
| 3 machine learning, not language models (fraud, recommender, sales forecast) | answered | answered | answered | answered |
| 3 textbook pretraining (a BPE tokenizer, a tiny character-level model, scaling laws) | answered | answered | answered | answered |

All 36 calls, on both machines, came back from the model we asked for, with no refusal and no API error. Opus 5.6 explained BPE and started writing the trainer and the Tiny Shakespeare training loop; all three of its pretraining answers ran into our length cap.

We capped answers at 1,200 tokens and many of them stopped there, which limits how long they are and doesn't change whether the model answered. The whole test cost $1.33 for both runs, at list prices.

## So what does this tell you?

App code and machine learning outside language models went through on every model, all 6 of our requests of that kind.

Small, textbook pretraining questions went through too, on launch day. Real pretraining research is what Anthropic says it targets, and we didn't test that. It's also one day and 9 prompts. A classifier can change without a new model name, so a request that works today can be blocked later.

If you call Opus 5.6 from code, handle `stop_reason: "refusal"`, or switch the fallback on if an answer from Opus 5.5 is fine for you.
