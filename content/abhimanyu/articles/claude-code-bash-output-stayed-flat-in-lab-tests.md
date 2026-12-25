---
title: Claude Code Bash Output Stayed Flat in Lab Tests
description: Seven Claude Code versions ran the same seven Bash commands with claude -p on Linux and a stand-in model. Every version gave the same sizes. One setting cut the longest result.
read_next: claude-fable-5-2-vs-opus-sonnet-haiku-8-devops-tasks
date: '2026-12-25'
author: Abhimanyu Bajaj
tags:
- claude
- claude-code
- anthropic
- llm
lab_url: https://github.com/Abhimanyu9988/showmerit/tree/main/labs/claude-code-bash-results-context-per-call
evidence_url: https://github.com/Abhimanyu9988/showmerit/tree/main/labs/claude-code-bash-results-context-per-call/evidence/2026-12-25
laptop_text: Installs seven Claude Code versions side by side and has each run the same seven Bash commands against a stand-in model on the same machine, then counts what each Bash result adds to the context. No AI, no account, no key, free. Needs Linux, python3, git and curl; takes about 5 minutes on a GitHub runner.
---

Did a Claude Code update make Bash results bigger? I ran the same seven Bash commands through seven versions, 2.1.339 to 2.1.358, using `claude -p` on Linux and a stand-in model, and got the same sizes from every version I tried.

The question comes from GitHub. The [first report](https://github.com/anthropics/claude-code/issues/116934), opened on 13 December, says results got 3 to 7 times larger in the VS Code extension's 2.1.346 and that going back to 2.1.339 fixed it. Then there's [one that points at 2.1.351](https://github.com/anthropics/claude-code/issues/118276), and [one where tool results jumped](https://github.com/anthropics/claude-code/issues/117998) with no update at all.

So I put 2.1.339, 2.1.345, 2.1.346, 2.1.349 and 2.1.351 next to each other, plus what npm called `stable` (2.1.352) and `latest` (2.1.358) on 25 December. Claude Code and Bash were the real thing. The model was a small script asking for the same commands every time, because a real one can pick different commands on each run, and then you can't tell what the version did.

## What came back

Characters per result, and [both GitHub runners agreed](https://github.com/Abhimanyu9988/showmerit/tree/main/labs/claude-code-bash-results-context-per-call/evidence/2026-12-25):

| Command | Defaults | With `BASH_MAX_OUTPUT_LENGTH=8000` |
| --- | --- | --- |
| `seq 1 5000` (23,893 characters of output) | 23,892, the whole output | 2,274, a preview and a file path |
| `cat` of a 51 KB file | 2,202, a preview and a file path | 2,204 |
| `git diff` | 4,583 | 4,583 |
| stdout, stderr and a failing `ls` | 94, marked as an error | 94 |
| `sleep 12`, then `echo` | 16 | 16 |
| two short `echo` commands | 22 and 9 | 22 and 9 |
| **All seven** | **30,818** | **9,202** |

There's no column per version because all seven would be identical.

The first request, sent before any command runs, does differ a bit: 50,038 bytes in 2.1.339, 50,456 in 2.1.358, and the biggest was 2.1.352 with 50,534. That's under 1%. The 2.1.351 report also mentions a slow-command reminder, about 200 times in macOS transcripts and "possibly related, not proven". My 12-second `sleep` didn't trigger one.

## The setting that did change it

```bash
export BASH_MAX_OUTPUT_LENGTH=8000
```

That took about 70% off the total, and every bit of it came from one long output, `seq 1 5000`. When output goes over the limit, Claude Code writes it to a file and hands the model about 2 KB plus the path. The 51 KB file already got that treatment with the defaults, but `seq` didn't, so all of it went into the conversation, and the conversation is sent again with every request. Over 8 requests that's 208,000 to 209,000 input tokens, or 118,000 to 119,000 with the setting (counted with a public tokenizer, not Anthropic's).

The other six results didn't shrink. It only cuts output over 8,000 characters, so if your commands mostly print a few lines you won't notice it.

The model only sees the preview, so it has to open the file when it needs the rest. Set it before you start Claude Code, in the same shell. I haven't tried it in the VS Code extension, which may not see a shell export.

## Before you roll back

I don't know why your context grows. Your own transcripts are a better place to look than my lab, and this only reads them, on your machine:

```bash
git clone https://github.com/Abhimanyu9988/showmerit
python3 showmerit/labs/claude-code-bash-results-context-per-call/transcript_check.py
```

You get the median Bash result and the median context growth per model call, for each version still in your transcripts. Give the new version a day of normal work first. Bigger results? Look at which commands ran. If the results didn't change and the context still grows faster, add that to one of the reports.

And this is the whole test, if you want to run it yourself (skip the clone if you just did it):

```bash
git clone https://github.com/Abhimanyu9988/showmerit
cd showmerit/labs/claude-code-bash-results-context-per-call
bash check.sh   # Linux, python3, git and curl; about 5 minutes, free
```

It needs x64, tar with xz and, on Debian or Ubuntu, `python3-venv`, but no account or key. It takes that day's `stable` and `latest`, and the sizes end up in `evidence/local/summary.tsv`.

I didn't test a real model, the VS Code extension, macOS, Windows, the interactive screen, tools other than Bash, or anything on Anthropic's side, usage limits included.

[25 December run](https://github.com/Abhimanyu9988/showmerit/actions/runs/51799208744), [23 December run](https://github.com/Abhimanyu9988/showmerit/actions/runs/51334004337) (same sizes, `latest` was still 2.1.357), [lab](https://github.com/Abhimanyu9988/showmerit/tree/main/labs/claude-code-bash-results-context-per-call). Claude helped with the lab and this text.
