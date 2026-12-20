---
title: 'Claude Fable 5.2 vs Opus 5.5, Sonnet 5.5 and Haiku 5.5: 8 DevOps Tasks, All Correct, a 66x Price Gap'
description: Anthropic's newest model, Claude Fable 5.2, costs 80 times Haiku 5.5 per token. I gave all four current Claude
  models the same 8 everyday DevOps tasks and checked every answer with code. All four got 8 of 8, in both runs. The 8 tasks
  cost $0.2436 on Fable 5.2 and $0.0037 on Haiku 5.5 in run 1, 66 times less, and Haiku had the shortest median response time.
date: '2026-12-10'
read_next: gpt-6-3-astra-vs-claude-8-devops-tasks
linkedin_date: '2026-12-10'
author: Abhimanyu Bajaj
tags:
- claude
- anthropic
- devops
- llm
lab_url: https://github.com/Abhimanyu9988/showmerit/tree/main/labs/claude-fable-5-2-vs-opus-sonnet-haiku-8-devops-tasks
evidence_url: https://github.com/Abhimanyu9988/showmerit/tree/main/labs/claude-fable-5-2-vs-opus-sonnet-haiku-8-devops-tasks/evidence
laptop_text: Sends the same 8 DevOps tasks to Claude Fable 5.2, Opus 5.5, Sonnet 5.5 and Haiku 5.5, checks every answer with
  code (runs the jq filter, the regex, the cron schedule and the Python fix, parses the YAML, compares exact numbers) and
  prices each call from the usage the API returns. Needs python3, jq and an Anthropic API key with a spend limit; about $0.45 a run.
linkedin: |-
  Claude's newest model cost 66x more in my test.
  All 4 models got the same 8 answers right.

  Here's what that means for the model you pick for DevOps work.

  What I tested
  Claude Fable 5.2 (Anthropic's newest), Opus 5.5, Sonnet 5.5 and Haiku 5.5. The same 8 everyday tasks: a jq filter, a cron schedule, a regex for Kubernetes names, a Python bug fix, CIDR overlap, pod requests with an init container, a broken Deployment, 400 lines of events.

  How I checked
  No model graded anything. Code ran each jq filter, regex, cron schedule and Python fix, parsed the YAML and compared exact numbers. 2 runs on 2 GitHub runners.

  What happened (run 1, all 8 tasks)
  ↳ Every model: 8 of 8 correct, in both runs
  ↳ Fable 5.2: $0.2436
  ↳ Opus 5.5: $0.1358
  ↳ Sonnet 5.5: $0.0619
  ↳ Haiku 5.5: $0.0037

  Haiku also had the shortest median wait: 2.2 s.

  What to watch
  These are short tasks with one right answer. Fable is pitched at long, hard, agentic work, which this doesn't test.

  Check yours
  1. Take 10 real tasks from your week that have a checkable answer
  2. Run them on the cheapest model first
  3. Move up only where it gets one wrong

  Which DevOps task have you seen a small model get wrong?

  Full lab, prompts, every answer and raw output: https://showmerit.com/abhimanyu/articles/claude-fable-5-2-vs-opus-sonnet-haiku-8-devops-tasks/

  #Claude #DevOps #AI #showmerit
---
Anthropic released **Claude Fable 5.2** on 9 Nov 2026 and pitches it at demanding reasoning and long-horizon agentic work.
It's also the priciest of Claude's four current models: $8 per million input tokens and $40 per million output tokens, against $0.10
and $0.50 for Haiku 5.5. If you use Claude for DevOps chores, the question is simple: **does paying for the bigger model
get you more right answers on the tasks you actually do?**

So I gave all four current Claude models the same 8 everyday DevOps tasks, and let code, not a model, decide what was right.

**All four models got all 8 right, in both runs. The 8 tasks cost $0.2436 on Fable 5.2 and $0.0037 on Haiku 5.5 in run 1,
66 times less (70 times in run 2). Haiku also had the shortest median response time.**

**TL;DR**
- **Same score.** Fable 5.2, Opus 5.5, Sonnet 5.5 and Haiku 5.5: 8 of 8 each, in both runs. 64 calls, no retries, every one
  finished normally (`end_turn`).
- **Very different bills.** Run 1, all 8 tasks: Fable $0.2436, Opus $0.1358, Sonnet $0.0619, Haiku $0.0037. Run 2 agreed
  ($0.2600, $0.1336, $0.0645, $0.0037).
- **Per 1,000 such tasks** (run 1 rate): about $30.45 on Fable, $16.97 on Opus, $7.73 on Sonnet, $0.46 on Haiku.
- **Haiku wrote the most and still cost the least:** 4,138 output tokens in run 1, against 2,892 for Fable.
- **Not tested:** long multi-step agent work and hard open-ended reasoning, which is what Fable is pitched at, or large
  codebases. One answer per model per task per run, default settings.

New to this? Here's a one-minute explainer first: **[Is a more expensive AI model better? (YouTube Short)](https://youtube.com/shorts/zIB1166zZcA)**.

## Check your own workload first

- **Collect 10 real tasks with a checkable answer** from your week: a filter, a schedule, a config fix, a count from logs.
- **Write the check before you ask**: a command that runs the answer, or the exact value you expect. That's what made this
  lab cheap to trust.
- **Run the cheapest model first**, and move a task to a bigger model only where the check fails.
- **Keep the check in your pipeline** if a model writes config for you. Here every answer happened to be right; the check
  is what tells you when one isn't.

## Why it matters

Claude's four current models differ in price far more than in name. Per million tokens, from
[Anthropic's pricing page](https://platform.claude.com/docs/en/about-claude/pricing) on 9 Dec 2026:

| Model | Input | Output | Listed by the API as created |
| --- | --- | --- | --- |
| Claude Fable 5.2 | $8 | $40 | 2026-11-09 |
| Claude Opus 5.5 | $4 | $20 | 2026-09-21 |
| Claude Sonnet 5.5 | $2 | $10 | 2026-09-28 |
| Claude Haiku 5.5 | $0.10 | $0.50 | 2026-10-07 |

Haiku 5.5's price is its tier for prompts up to 100,000 tokens, which every prompt here was. The dates are the
`created_at` values the [Models API](https://platform.claude.com/docs/en/models/overview) returned during the run. Anthropic's
models page recommends Fable 5.2 for "demanding reasoning, long-horizon agentic work", and Haiku 5.5 for high-volume,
latency-sensitive tasks such as classification, extraction and routing. Everyday DevOps questions sit somewhere in between,
so I measured.

## How the lab works

[`run.py`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/claude-fable-5-2-vs-opus-sonnet-haiku-8-devops-tasks/run.py)
sends each model the same 8 prompts, one call per task, through the Messages API with nothing set except `max_tokens`
16000, so each model runs at its default effort. Each prompt asks for the final answer inside `<answer>` tags. Then code
checks it:

| Task | What the model got | How the answer was checked |
| --- | --- | --- |
| `cidr` | 6 candidate CIDR blocks and an existing /18 | overlap list and AWS usable addresses vs Python's `ipaddress` |
| `jq` | `kubectl get pods -o json` output | the filter is run with `jq -r`; its lines must equal the expected pod list |
| `regex` | the DNS-1123 label rule | `re.fullmatch` on 7 valid and 9 invalid names |
| `cron` | every 15 min, 09:00-17:45, Monday to Friday | the 5 fields expanded minute by minute over February 2027 |
| `python_fix` | a buggy duration parser | 14 assertions in a subprocess with an empty environment |
| `logs` | 400 Kubernetes event lines | pod, count and first timestamp of the most OOMKilled pod |
| `requests` | a Deployment with an init container | total CPU and memory requests across 3 replicas |
| `yaml_fix` | a Deployment `kubectl apply` rejects | the YAML is parsed and 7 properties checked |

The checks accept any correct form, not one expected string: `MON-FRI` and `1-5` both pass the cron check, any regex that
sorts all 16 names right passes, and any jq filter whose output matches passes. Before spending anything, a mock mode fed
the checks canned answers, including a wrong one, to prove they pass and fail correctly.

Every call is priced from the token counts the API returned, times the list prices above. GitHub Actions ran it twice, on
two separate runners ([run 48423673707](https://github.com/Abhimanyu9988/Abhimanyu9988.github.io/actions/runs/48423673707)),
with the four models in parallel and each model's 8 tasks in order.

## What the runs showed

![Summary of run 1 and run 2 from evidence/run1 and run2 summary.txt: every model 8 of 8, cost per run and median seconds](/abhimanyu/articles/claude-fable-5-2-vs-opus-sonnet-haiku-8-devops-tasks/summary.png)

| Model | Correct, run 1 / run 2 | Cost of 8 tasks, run 1 / run 2 | × Haiku, run 1 / run 2 | Median seconds per answer, run 1 / run 2 |
| --- | --- | --- | --- | --- |
| Fable 5.2 | 8/8 / 8/8 | $0.2436 / $0.2600 | 66.4× / 70.1× | 2.6 / 3.4 |
| Opus 5.5 | 8/8 / 8/8 | $0.1358 / $0.1336 | 37.0× / 36.0× | 3.8 / 3.4 |
| Sonnet 5.5 | 8/8 / 8/8 | $0.0619 / $0.0645 | 16.9× / 17.4× | 2.7 / 3.0 |
| Haiku 5.5 | 8/8 / 8/8 | $0.0037 / $0.0037 | 1× | 2.2 / 2.0 |

Three things stand out.

**The score didn't separate them.** Every model answered every task right, both times, including two easy-to-misread
cases: the init container rule (an init container's request counts when it's larger than the app containers' sum, so 3,000
millicores, not 2,250) and a regex that must accept a 63-character name and reject a 64-character one.

**Input decided much of the price.** Each model received the same 15,994 input tokens for the 8 prompts. Those cost Fable
$0.128 before a single output token, just over half of its run 1 cost, and Haiku $0.0016. The 400 event lines alone were
13,140 of those tokens, or $0.105 on Fable. If your prompts carry logs, input price matters as much as output price.

**More words, smaller bill.** Haiku produced the most output tokens in both runs (4,138 in run 1, 4,219 in run 2). Fable
wrote the fewest in run 1 (2,892); in run 2 Sonnet did (3,252, against Fable's 3,300). The token counts are what the API's `usage` field reported. At an 80 times lower output price, writing
more still cost Haiku far less.

The slowest single answer per model, run 1: Fable 7.9 s, Opus 9.3 s, Sonnet 5.2 s, Haiku 3.6 s. Those times are
measured from a GitHub runner and include the network, so treat them as rough.

Every prompt, every model's full text answer and every check's verdict are in the evidence:
[`results.tsv`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/claude-fable-5-2-vs-opus-sonnet-haiku-8-devops-tasks/evidence/run1/results.tsv),
[`prompts.json`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/claude-fable-5-2-vs-opus-sonnet-haiku-8-devops-tasks/evidence/run1/prompts.json)
and [`answers/`](https://github.com/Abhimanyu9988/showmerit/tree/main/labs/claude-fable-5-2-vs-opus-sonnet-haiku-8-devops-tasks/evidence/run1/answers).

## Try it yourself

```bash
git clone https://github.com/Abhimanyu9988/showmerit
cd showmerit/labs/claude-fable-5-2-vs-opus-sonnet-haiku-8-devops-tasks
MOCK=1 bash check.sh                               # free: proves the checks with canned answers
CLAUDE_LAB_API_KEY=<a key with a spend limit> bash check.sh   # about $0.45 a run
```

Needs python3 and jq. Results land in `evidence/local/`. To test your own tasks, add one to `run.py` with a prompt and
a check function; the summary picks it up.

## What this lab didn't test

- **Long, multi-step agent work and demanding reasoning** without a short checkable answer. That's what Fable 5.2 is
  pitched at, and these 8 tasks don't measure it. Large codebases weren't tested either.
- **Harder versions of these tasks.** Every model scored 8 of 8, so this set can't rank them on accuracy. It only shows that
  for tasks this size, the cheapest model was enough.
- **More samples.** One answer per model per task per run, two runs. A model that's right 9 times in 10 could pass both.
- **Other settings:** higher or lower effort, prompt caching, the Batch API, Bedrock or Vertex prices.
- A first pair of runs (GitHub Actions run 48423240426) also scored 8 of 8 for every model; its files couldn't be
  downloaded, so the evidence linked here is from the second pair.

## Every file in this lab

- [`README.md`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/claude-fable-5-2-vs-opus-sonnet-haiku-8-devops-tasks/README.md)
- [`check.sh`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/claude-fable-5-2-vs-opus-sonnet-haiku-8-devops-tasks/check.sh)
- [`run.py`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/claude-fable-5-2-vs-opus-sonnet-haiku-8-devops-tasks/run.py)
- [`evidence/`](https://github.com/Abhimanyu9988/showmerit/tree/main/labs/claude-fable-5-2-vs-opus-sonnet-haiku-8-devops-tasks/evidence): both runs' logs, models list, prompts, results, summaries and every answer

## Sources

- [Claude models overview (Anthropic docs)](https://platform.claude.com/docs/en/models/overview)
- [Claude API pricing (Anthropic docs)](https://platform.claude.com/docs/en/about-claude/pricing)
- [Introducing Claude Fable 5.2 and Claude Mythos 5.2 (Anthropic)](https://www.anthropic.com/news/claude-fable-and-mythos-5-2)
