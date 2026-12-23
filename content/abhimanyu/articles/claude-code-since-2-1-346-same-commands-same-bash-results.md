---
title: 'Claude Code Since 2.1.346: Same Commands, Same Bash Results'
description: 'People report bigger Bash results and faster-growing context since Claude Code 2.1.346. I ran the same seven commands on seven versions, 2.1.339 to 2.1.357. Every result was the same size. One setting cut them by 70%.'
read_next: claude-fable-5-2-vs-opus-sonnet-haiku-8-devops-tasks
date: '2026-12-25'
linkedin_date: '2026-12-25'
author: Abhimanyu Bajaj
tags:
- claude
- claude-code
- anthropic
- llm
lab_url: https://github.com/Abhimanyu9988/showmerit/tree/main/labs/claude-code-bash-results-context-per-call
evidence_url: https://github.com/Abhimanyu9988/showmerit/tree/main/labs/claude-code-bash-results-context-per-call/evidence/2026-12-23
laptop_text: Installs seven Claude Code versions side by side and has each run the same seven Bash commands against a stand-in
  model on the same machine, then counts what each Bash result adds to the context. No AI, no account, no key, free.
  Needs Linux, python3, git and curl; takes about 5 minutes on a GitHub runner.
linkedin: |-
  Claude Code users report their context filling up faster since 2.1.346.

  So I checked what Claude Code itself sends back after a Bash command.

  Same 7 commands, 7 versions (2.1.339 to 2.1.357), 2 machines.
  Every Bash result was the same size, to the character.

  What did make a difference was one setting:
  BASH_MAX_OUTPUT_LENGTH=8000

  With it, the same 7 commands sent 9,202 characters back to the model instead of 30,818.
  Anything longer is saved to a file, and the model gets a 2 KB preview and the path.

  What I take from it:
  1. If your context grows faster, look at which commands ran, not only at the version.
  2. Long command output is the part you can control today.
  3. Check your own transcripts before and after an update. The script is free.

  My test used a stand-in model, so it shows what Claude Code adds, not what a model chooses to run.

  The tables and the script: https://showmerit.com/abhimanyu/articles/claude-code-since-2-1-346-same-commands-same-bash-results/

  Have you seen your context grow faster after an update?

  #claudecode #anthropic #ai #devtools #showmerit
---

Since mid-December, Claude Code users have been reporting that their context fills up faster. The [biggest report](https://github.com/anthropics/claude-code/issues/116934), with 68 reactions, says Bash results became 3 to 7 times larger in 2.1.346, and that going back to 2.1.339 fixed it. [Another](https://github.com/anthropics/claude-code/issues/118276) points at 2.1.351. [A third](https://github.com/anthropics/claude-code/issues/117998) saw the same jump with no update at all.

One of them asks what I wanted to know too: how can you check, before updating, that a new version doesn't do this?

So I gave seven Claude Code versions the same seven commands and counted what each one sent back to the model.

## What I ran

Claude Code and Bash were real. The model was a small stand-in on the same machine that asks for the same commands every time, so there was no AI, no account and no key. It kept every request Claude Code sent.

The versions: 2.1.339, 2.1.345 (the one before 2.1.346), 2.1.346, 2.1.349, 2.1.351, 2.1.352 (npm `stable` on the day) and 2.1.357 (`latest`), installed side by side with auto-update off. Each ran the commands once with the defaults and once with `BASH_MAX_OUTPUT_LENGTH=8000`. Two GitHub runners did it all on 23 December, and [every character count matched](https://github.com/Abhimanyu9988/showmerit/tree/main/labs/claude-code-bash-results-context-per-call/evidence/2026-12-23).

## Every version sent back the same

Characters of each Bash result Claude Code sent to the model. The numbers are the same in all seven versions:

| Command | Defaults | With `BASH_MAX_OUTPUT_LENGTH=8000` |
| --- | --- | --- |
| `seq 1 5000` (23,893 characters of output) | 23,892, the whole output | 2,274, a preview and a file path |
| `cat` of a 51 KB file | 2,202, a preview and a file path | 2,204 |
| `git diff` | 4,583 | 4,583 |
| stdout, stderr and a failing `ls` | 94, marked as an error | 94 |
| `sleep 12`, then `echo` | 16 | 16 |
| two short `echo` commands | 22 and 9 | 22 and 9 |
| **All seven** | **30,818** | **9,202** |

So for the same command, no version sent more back. [One report](https://github.com/anthropics/claude-code/issues/118276) wondered whether a reminder gets added after slow commands. None did, in any version. The only reminder blocks were the git status and the commit note in the first request, the same in all seven.

What did change between versions is the first request, before any command: 50,456 bytes in 2.1.357 against 50,038 in 2.1.339, under 1% more. After that, every request grew by the same amount in every version.

## The setting that made a difference

When a command prints more than the limit, Claude Code saves the output to a file and gives the model about 2 KB of it plus the path. The 51 KB file got that treatment by default. The 23,893 characters of `seq` did not, so the whole output went into the context.

`BASH_MAX_OUTPUT_LENGTH=8000` lowers that limit. With it, the same seven commands sent 9,202 characters back instead of 30,818, about 70% less. Across the whole job of 8 requests, that's about 118,000 tokens instead of 208,000 (an estimate with a public tokenizer, not Anthropic's count). It worked the same in all seven versions.

The trade-off: the model sees only the preview, and has to read the file if it needs the rest.

## What this means if your context grows faster

In this test, the growth didn't come from Claude Code packing the same output differently. That leaves what the model chooses to run, and things on Anthropic's side, which this test can't see. [The third report](https://github.com/anthropics/claude-code/issues/117998) points the same way: same version, sudden change.

So before you roll back, look at your own transcripts. This script reads them and prints, per version, the median Bash result and how much the context grew per model call. It only reads files on your machine:

```bash
git clone https://github.com/Abhimanyu9988/showmerit
python3 showmerit/labs/claude-code-bash-results-context-per-call/transcript_check.py
```

Run it after a day on the new version and compare the lines. If the Bash results are bigger for the same kind of work, look at which commands ran. If they're the same size but the growth per call isn't, that's worth adding to the reports above.

## Try it yourself

```bash
git clone https://github.com/Abhimanyu9988/showmerit
cd showmerit/labs/claude-code-bash-results-context-per-call
bash check.sh   # Linux, python3, git and curl; about 5 minutes, free
```

It downloads Node.js 24, installs the versions, and writes `evidence/local/summary.tsv`, one line per version and setting. To try the cap in your own sessions, set it before you start Claude Code:

```bash
export BASH_MAX_OUTPUT_LENGTH=8000
```

## What I didn't test

- A real model, so not which commands a model picks or how long its answers are.
- Anything on Anthropic's side, and plan or usage limits.
- The VS Code extension (the biggest report is about it), macOS, Windows and the interactive screen. This was the npm package with `claude -p` on Linux.

Lab and evidence: [the run](https://github.com/Abhimanyu9988/showmerit/actions/runs/51334004337), [the lab](https://github.com/Abhimanyu9988/showmerit/tree/main/labs/claude-code-bash-results-context-per-call).
