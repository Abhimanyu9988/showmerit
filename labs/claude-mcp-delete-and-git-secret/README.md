# Claude and the official MCP servers of 18 December 2026: who gets asked before a delete, and did you get the Git fix?

Run on 20 December 2026, two machines, the same answers on both (only the seconds differ): https://github.com/Abhimanyu9988/showmerit/actions/runs/50661517363

Claude Code 2.1.353 (`latest`) and 2.1.352 (`stable`) are the real ones. The model is a stand-in on the same machine, so this shows what happens when Claude calls a tool. It doesn't show when Claude would choose to. No AI, no account, no key. Every token is made up.

Run it: `bash check.sh`, about 14 minutes, Linux amd64. It waits 11 minutes on purpose, until PyPI's cache time has passed.

## A. The file server can delete now
`@modelcontextprotocol/server-filesystem` 2.5.0 has two new tools, `delete_file` and `delete_directory`. Plain `npx -y @modelcontextprotocol/server-filesystem` went from 2.4.3 to 2.5.0 by itself, from 16 tools to 18.

| How Claude Code was started | Did the server ask? | Answer it got | The file |
|---|---|---|---|
| `claude -p`, nothing allowed | no, Claude Code refused first | - | still there |
| `claude -p`, the server's tools allowed | yes | cancel, by itself | still there |
| `claude -p --dangerously-skip-permissions` | yes | cancel, by itself | still there |
| the same two, server started with `--allow-unconfirmed-delete` | yes | cancel, by itself | still there |
| `claude -p`, with an `Elicitation` hook that says yes | yes | accept, from the hook | **deleted** |
| server started with `--read-only` | the tool isn't there | - | still there |
| a program that can't ask | no, refused | - | still there |
| a program that can't ask, with `--allow-unconfirmed-delete` | no | - | **deleted** |

The rows with `claude -p` are the same in 2.1.352. A folder with a hidden file in it wasn't deleted, an empty one was (both with the hook).

At the keyboard (2.1.353) the question looks like this, also with `--dangerously-skip-permissions`:

```
  MCP server “filesystem” requests your input
  Delete the file "/…/notes.txt"? This cannot be undone.
  ❯ confirm*:  not set
               Select to delete it. Anything else deletes nothing.
    Accept    Decline
```

Pressing Enter three times deleted nothing ("This field is required"). Space, then Accept, deleted the file. Esc kept it.

Not tested: Claude Desktop, macOS, Windows, and Claude deleting files with its own Bash tool, which has nothing to do with this question.

## B. The Git server and a secret in a remote
`mcp-server-git` 2026.12.11 hid the token in a normal `https://user:token@host` remote. It showed it in two rare forms: `ext::some-helper --token …`, and an address that starts with `//`. 2026.12.18 hides all four we tried.

| Started on Linux with | Which version ran after the fix was out |
|---|---|
| `uvx mcp-server-git`, seconds later | the old one |
| `uvx mcp-server-git`, 12 minutes later | the fixed one |
| `uvx mcp-server-git`, after an earlier `uv tool install mcp-server-git` | **still the old one** |
| `uvx mcp-server-git@latest`, same machine | the fixed one |
| `uvx mcp-server-git`, after `uv tool upgrade mcp-server-git` | the fixed one |

"Before the fix" was made with a small copy of PyPI's index (`old_index.py`) that leaves out 2026.12.18 and passes on everything else, cache times included. uv 0.14.0.

## C. The first 3 lines of a big file without line breaks
| File | 2.4.3 | 2.5.0 |
|---|---|---|
| 1 MB | 0.4 s | 0.02 to 0.03 s |
| 8 MB | 21 and 25 s | 0.1 s |

The project fixed B and C itself on 18 December. We didn't find those two, we tried them out.
