# Claude Code and a failed CI build: the whole log, or only the part above the error?

Three real failed GitHub Actions builds of ours. Their logs were saved on 23 Dec 2026 with the newest GitHub CLI of that day, 2.108.0:

    gh run view <run-id> --log-failed > builds/<name>.log

On these runs `--log-failed` prints the whole failed job, set-up and clean-up included: every line says `UNKNOWN STEP`, because the log download GitHub serves now holds one file per job, not per step. For a build with one job it is as long as `--log`.

The lab asks Claude Code the same question (prompt.txt) about each build, in a fresh session with no tools, two ways, two tries each:
- **whole**: the full `--log-failed` output
- **cut**: only the 60 lines above the first error line: `grep -B 60 -m 1 '##\[error\]'`

A script checks whether the answer names the real cause (builds.json), and keeps the tokens, the cost and the time.

| Build | Run | Real cause |
|---|---|---|
| php-image | [50254302646](https://github.com/Abhimanyu9988/showmerit/actions/runs/50254302646) | the image php:8.5.14-apache is not on the runner |
| flink-script | [50160953249](https://github.com/Abhimanyu9988/showmerit/actions/runs/50160953249) | a bash syntax error in check.sh, line 65 |
| live-check | [50371731152](https://github.com/Abhimanyu9988/showmerit/actions/runs/50371731152) | one FAIL line 45 lines above the error line, among 39 OK and 1 WARN |

Run it: `CLAUDE_LAB_API_KEY=... bash check.sh` (node, python3, grep; a key with a spend limit). Results: evidence/run1 and evidence/run2.

## Try it on your own build
    gh run view <run-id> --log-failed | grep -B 60 -m 1 '##\[error\]' | claude -p "Why did this build fail?"

Limits: three builds, all of them with the cause near the error line. When the cause sits much higher (an earlier step that passed but did something wrong), 60 lines can miss it: then send the whole log. The log goes to the model, so look for secrets first (GitHub masks the ones it knows as ***).
