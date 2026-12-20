# Claude Code's built-in `find`: does `-prune` with `-delete` empty the folder it should skip?

Claude Code 2.1.353 (18 December 2026) [says](https://code.claude.com/docs/en/changelog) it fixed `find` commands with both `-prune` and `-delete` that deleted files in the pruned folder. This lab runs such commands through Claude Code's real Bash tool, on 2.1.352 and 2.1.353 from npm and on what the official installer's `stable` channel gives that day, and runs the same commands with the machine's own `find`.

No AI model is used: `fake_model.py` runs on the same machine and answers with one fixed command. No account, no key, $0. Only throwaway folders are touched.

```bash
bash labs/claude-code-find-prune-delete/check.sh
```

## Result, 20 December 2026: the same on two machines

Run: https://github.com/Abhimanyu9988/showmerit/actions/runs/50583254366 . Full tables: `evidence/run1/results.tsv`, `evidence/run2/results.tsv`. That day npm's `stable` tag and the official installer's `stable` channel both gave 2.1.352, the same file.

| Command | Linux's own find | Claude Code 2.1.352 | Claude Code 2.1.353 |
|---|---|---|---|
| `find . -path ./keep -prune -o -type f -delete` | refuses, deletes nothing | deletes everything, `keep` too, no message | refuses, deletes nothing |
| `find . -name keep -prune -o -name '*.txt' -delete` | refuses, deletes nothing | deletes everything, `keep` too, no message | refuses, deletes nothing |
| `find . -name node_modules -prune -o -type f -name '*.txt' -delete` | refuses, deletes nothing | deletes everything, `node_modules` too, no message | refuses, deletes nothing |
| `find . -path ./keep -prune -o -type f -exec rm {} +` | spares `keep` | spares `keep` | spares `keep` |
| `find . -type f -not -path './keep/*' -delete` | spares `keep` | spares `keep` | spares `keep` |

`GONE` in the tables means the file was deleted. In the tests with `keep`, the files outside `keep` were meant to go.

Not tested: macOS, Windows, other versions, and how often Claude writes such a command by itself.

The evidence files were copied from the run's job logs, because the artifact download was not available where this was written.
