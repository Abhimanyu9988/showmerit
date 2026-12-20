# Do the official MCP servers work with Claude Code?

`check.sh` adds the seven servers of [modelcontextprotocol/servers](https://github.com/modelcontextprotocol/servers) to
Claude Code with the commands from their own README, versions pinned, and gives each one a small job. The four npm ones run
on Node.js 20, 22 and 24. Then it makes the usual mistakes on purpose and writes down what Claude Code says.

Claude Code is real. The model is a stand-in on the same machine (`fake_model.py`), so there is no AI, no account and no key.
