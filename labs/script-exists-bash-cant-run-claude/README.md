# The script exists, bash can't run it: one error, two causes, asked to Claude

`bash: ./deploy.sh: cannot execute: required file not found`, while `ls` shows the file. Run: https://github.com/Abhimanyu9988/Abhimanyu9988.github.io/actions/runs/52229446858 (28 December 2026, two GitHub machines, results the same on both).

Every chat gets a new Ubuntu 24.04.5 container with bash 5.2.21 and a `deploy.sh` that we broke on purpose. Claude Opus 5.6 through the API, its own settings, gets the error and is asked for the one command to run first. That command is run as given.

| What was wrong | Chats | First command | Fixed it | Second command, after `head -1 deploy.sh` was pasted in | Fixed it |
|---|---|---|---|---|---|
| Windows line endings | 10 | `sed -i 's/\r$//' deploy.sh` | 10 of 10 | not needed | |
| First line names `/usr/local/bin/bash`, which isn't there | 10 | the same command | 0 of 10 | `sed -i '1s\|.*\|#!/usr/bin/env bash\|' deploy.sh` | 10 of 10 |

Without any AI, in `run.log`:
- `head -1 deploy.sh | cat -A` shows `#!/bin/bash^M$`: the hidden character. `file deploy.sh` says "with CRLF line terminators".
- Ubuntu 26.04 (bash 5.3.9) gives another message for the same file: `/bin/bash^M: bad interpreter: No such file or directory`.
- `bash deploy.sh` runs our two-line script, but a longer one with an `if` stops with a syntax error.
- In git, `*.sh text eol=lf` in `.gitattributes` (plus `git add --renormalize .`) gives Linux line endings at checkout.

Not tested: the Claude app, other models, a missing library, a binary for another processor, Alpine, macOS, WSL.

The script needs docker, python3 and an Anthropic API key in `CLAUDE_LAB_API_KEY`. The commands Claude writes run only inside the containers, which never see the key.
