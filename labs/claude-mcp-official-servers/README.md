# Do the official MCP servers work with Claude Code?

`check.sh` adds the seven servers of [modelcontextprotocol/servers](https://github.com/modelcontextprotocol/servers) to
Claude Code with the commands from their own README, versions pinned, and gives each one a small job. The four npm ones run
on Node.js 20, 22 and 24. Then it makes the usual mistakes on purpose and writes down what Claude Code says.

Claude Code is real. The model is a stand-in on the same machine (`fake_model.py`), so there is no AI, no account and no key.

## What came out, 20 December 2026, two machines, the same on both

Run: https://github.com/Abhimanyu9988/showmerit/actions/runs/50589084309 (raw tables in `evidence/`). Claude Code 2.1.353.

| Server | Node.js 24 | Node.js 22 | Node.js 20 |
|---|---|---|---|
| filesystem 2.5.0 | works | works | **fails to connect** |
| memory 2.2.4 | works | works | works |
| sequential-thinking 2.2.2 | works | works | works |
| everything 2.5.0 (a test server) | works | works | works |

fetch, git and time (all 2026.12.18, with `uvx`) work too. The READMEs ask for Node.js 24 or later.

**The memory is gone after an update.** Started with the plain `npx` command, the memory server keeps its file inside npx's
own folder. Version 2.2.3 remembered, then npx updated it to 2.2.4 and the memory was empty, the file no longer on the disk.
With `MEMORY_FILE_PATH` set to a file of our own it survived. (The old version came from npm's `before` setting; the rest is
what npx does by itself.)

**"Connection closed" had several different reasons here.** `claude --debug-file mcp.txt mcp list` writes down the real one:

| What we did wrong | What the file says |
|---|---|
| full path to `npx`, but no `node` on the PATH (nvm) | `env: 'node': No such file or directory` |
| `npx @modelcontextprotocol/server-fetch`, `-git` or `-time`: they're Python, use `uvx mcp-server-fetch` | `npm error 404 Not Found` |
| a folder that doesn't exist | `None of the specified directories are accessible` |
| a folder that isn't a Git repository | `is not a valid Git repository` |
| an API key that's missing | `BRAVE_API_KEY environment variable is required` |
| filesystem on Node.js 20 | `'util' does not provide an export named 'getSystemErrorMessage'` (seen by starting the server by hand) |

**Connected doesn't mean it works.** The filesystem server without a folder says Connected, and every call fails. The old
`server-github` and `server-puppeteer` packages say Connected as well, and npm lists both as archived and unmaintained.

Not tested: macOS, Windows, Claude Desktop, the other servers in the MCP registry, how often a real model picks the right tool.
