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

Files in `evidence/run1` and `evidence/run2` (two machines): `summary.tsv` (one line per case), `results.tsv` (each Bash
result), `requests.tsv` (each request), `reminders.txt` (every `<system-reminder>` block the first time it appears),
`results-text.jsonl` (start and end of each result), `transcript-check*.txt`, `versions.txt`.
