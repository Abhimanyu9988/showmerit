# What do MCP servers add to every message in Claude Code?

`check.sh` starts Claude Code with 0, 1, 3, 5 and 7 of the official MCP servers and counts what it sends to the model. Once with
tool search, which is the default, and once without. Then it tries the settings and gateways that switch tool search off.

Claude Code and the servers are real. The model is a stand-in on the same machine (`stand_in.py`), so there is no AI, no account
and no key. Characters are exact. Tokens are an estimate with OpenAI's `o200k_base`, because Anthropic's own count needs an account.

## What came out, 20 December 2026, two machines

Run: https://github.com/Abhimanyu9988/showmerit/actions/runs/50606638952 (tables in `evidence/`). Claude Code 2.1.353. Every
character count was the same on both machines. The token estimates for one message differ by 3 or 4.

The first message, before any work:

| MCP servers | Tool search on (default) | Tool search off |
|---|---|---|
| 0 | 49,492 characters, about 11,600 tokens | 78,763, about 18,900 |
| 1 (filesystem) | 50,151, about 11,800 | 97,873, about 23,400 |
| 3 (+ memory, fetch) | 50,434, about 11,900 | 108,157, about 25,900 |
| 5 (+ git, time) | 51,172, about 12,100 | 119,383, about 28,800 |
| 7 (+ sequential-thinking, everything) | 55,969, about 13,300 | 139,859, about 33,900 |

**With the default, seven servers with 70 tools add about 1,600 tokens.** Claude gets the names of the tools, and the full
definition of one only after it asks for it.

**Without tool search the message grows even if you have no MCP server:** about 7,300 tokens more, because eleven of Claude
Code's own tools, such as WebSearch and NotebookEdit, are then written out too.

What switched it off here, with seven servers:

| Setting | First message |
|---|---|
| `ENABLE_TOOL_SEARCH=false` | about 33,900 tokens |
| `CLAUDE_CODE_DISABLE_EXPERIMENTAL_BETAS=1`, the switch the docs give for gateways that refuse new fields | about 33,900 |
| the same, with `ENABLE_TOOL_SEARCH=true` next to it | about 33,900, it doesn't help |
| `ENABLE_TOOL_SEARCH=auto` (these tools stay under its 10% limit) | about 34,600 |
| a gateway that answers 400 to tool search: Claude Code sends the message again without it, and the output of `claude -p` doesn't mention it | about 34,700 |
| Claude Code 2.1.303 with `ANTHROPIC_BASE_URL` set | about 30,400 (2.1.304: about 12,100) |

Whole jobs, seven servers, everything Claude Code sent added up:

| Job | Default | Tool search off |
|---|---|---|
| save one fact with the memory server | 3 requests, about 40,700 tokens | 2 requests, about 68,000 |
| ten `echo` commands, no MCP server used | 11 requests, about 151,900 | 11 requests, about 378,700 |

That isn't the bill. Claude Code asks for prompt caching, and repeated text is then much cheaper.

The documentation says an organization can keep tool search on under `CLAUDE_CODE_DISABLE_EXPERIMENTAL_BETAS` through managed
settings, from 2.1.227. Three guesses at that setting in `/etc/claude-code/managed-settings.json` did nothing here (`env` with
`ENABLE_TOOL_SEARCH`, `toolSearchEnabled`, both variables in `env`), so we can't say how.

Not tested: a real account or a real gateway, macOS, Windows, Claude Desktop, connectors from claude.ai, other models than
claude-opus-5-5, whether Claude chooses tools better one way or the other, and the interactive screen.
