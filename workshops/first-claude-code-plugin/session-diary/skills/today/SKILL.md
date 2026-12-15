---
name: today
description: Show what I did with Claude Code today, from my session diary
disable-model-invocation: true
allowed-tools: Bash(node "${CLAUDE_PLUGIN_ROOT}/diary.mjs" today)
---

Here is today's session diary:

!`node "${CLAUDE_PLUGIN_ROOT}/diary.mjs" today`

Show me those lines as they are. Then sum up my day in one friendly sentence, using only what the lines say.
