# Claude Code's built-in `find`: does `-prune` with `-delete` empty the folder it should skip?

Claude Code 2.1.353 (18 December 2026) [says](https://code.claude.com/docs/en/changelog) it fixed `find` commands with both `-prune` and `-delete` that deleted files in the pruned folder. This lab runs such commands through Claude Code's real Bash tool, on 2.1.352 and 2.1.353 from npm and on what the official installer's `stable` channel gives that day, and runs the same commands with the machine's own `find`.

No AI model is used: `fake_model.py` runs on the same machine and answers with one fixed command. No account, no key, $0. Only throwaway folders are touched.

```bash
bash labs/claude-code-find-prune-delete/check.sh
```
