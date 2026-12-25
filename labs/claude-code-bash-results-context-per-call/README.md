# Did a Claude Code update make Bash results bigger?

`check.sh` installs several Claude Code versions side by side (2.1.339, 2.1.345, 2.1.346, 2.1.349, 2.1.351, and the npm
`stable` and `latest` of the run day) and has each one run the same seven Bash commands in the same folder: `seq 1 5000`,
`cat` of a 51 KB file, a `git diff`, a command that writes to stderr and fails, `sleep 12`, and two short `echo`s. Once with
the defaults and once with `BASH_MAX_OUTPUT_LENGTH=8000`.

Claude Code and Bash are real. The model is a stand-in on the same machine (`stand_in.py`) that asks for the same seven
commands every time, so there is no AI, no account and no key. It keeps every request Claude Code sends, and `count.py`
counts what each Bash result adds. Characters are exact; tokens are an estimate with OpenAI's `o200k_base`.

What this can show: what Claude Code itself sends back for the same command in each version. What it can't show: whether
the model chooses to run bigger commands, or anything that happens on Anthropic's side.

`transcript_check.py` is the check you can run yourself before and after an update. It reads the transcripts in
`~/.claude/projects` and prints, per version, the median Bash result and the median growth of the context per model call.
In this lab the stand-in reports a made-up usage (request bytes / 4), so the growth column only shows the script works.

Files in `evidence/<date>/run1` and `run2` (two machines): `summary.tsv` (one line per case), `results.tsv` (each Bash
result), `requests.tsv` (each request), `reminders.txt` (every `<system-reminder>` block the first time it appears),
`results-text.jsonl` (start and end of each result), `transcript-check*.txt`, `versions.txt`.

## Run again on 25 December 2026, two machines

Run: https://github.com/Abhimanyu9988/showmerit/actions/runs/51799208744 (evidence in `evidence/2026-12-25/`). `latest` was 2.1.358
by then, `stable` still 2.1.352. All seven Bash results had the same size as on 23 December, in every version and on both
machines: 30,818 characters with the defaults, 9,202 with the cap. The first request was 50,456 bytes in 2.1.358 and 50,038 in
2.1.339 on one machine, 2 bytes less each on the other. Whole job, estimated tokens: 208,043 to 209,039 with the defaults,
118,332 to 119,355 with the cap.

## What came out, 23 December 2026, two machines

Run: https://github.com/Abhimanyu9988/showmerit/actions/runs/51334004337 (evidence in `evidence/2026-12-23/`). Every character
count was the same on both machines. Only the token estimates differ a little, because each machine's temporary folder has
a different random name and that name is in the requests.

The Bash result Claude Code sent back to the model, in characters, the same in all seven versions (2.1.339, 2.1.345,
2.1.346, 2.1.349, 2.1.351, 2.1.352 = `stable`, 2.1.357 = `latest`):

| Command | Defaults | `BASH_MAX_OUTPUT_LENGTH=8000` |
|---|---|---|
| `seq 1 5000` (23,893 characters of output) | 23,892, the whole output | 2,274, a preview and the path of a file with the rest |
| `cat big.txt` (51 KB) | 2,202, a preview and the path | 2,204, the same |
| `git --no-pager diff` | 4,583 | 4,583 |
| stdout, stderr and a failing `ls` | 94, marked as an error | 94 |
| `sleep 12 && echo ...` | 16 | 16 |
| two short `echo`s | 22 and 9 | 22 and 9 |
| **all seven** | **30,818** | **9,202** |

- No version changed what it sends back for these commands.
- What did change: the first request. Its messages are 10,827 characters in 2.1.339 and 11,054 in 2.1.357 (227 more); the
  whole first request 50,038 and 50,456 bytes. Each later request grew by the same amount in every version.
- No version added a reminder after the slow command. The only `<system-reminder>` blocks, in every version, were the git
  status and the commit attribution in the first request.
- With the cap of 8,000, the whole job (8 requests) went from about 208,000 to about 118,000 tokens (estimates).
- `transcript_check.py` read the lab's own transcripts and gave the same Bash result sizes as `count.py` (largest 23,892).

Not tested: a real model (so not which commands a model chooses to run), anything on Anthropic's side, the VS Code
extension, macOS and Windows, and the interactive screen.
