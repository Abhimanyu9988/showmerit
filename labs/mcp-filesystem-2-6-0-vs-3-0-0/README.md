# The official MCP file server 3.0.0 against 2.6.0: a typo in an option or an argument now stops it

Run on 2 January 2027, two machines, the same answers on both: https://github.com/Abhimanyu9988/showmerit/actions/runs/53257176146

`@modelcontextprotocol/server-filesystem` 3.0.0 came out on npm on 1 January 2027, 21:25 UTC; 2.6.0 on 25 December 2026. Both tarballs are checked against the npm checksums pinned in `check.sh`. Node.js 24.24.0. The client is a very small program that lists the tools and makes one call (`mcp_ask.py`). It can't ask anybody anything. No Claude, no AI, no account, no key.

Run it: `bash check.sh`, about a minute, Linux amd64.

## What changed

| Case | 2.6.0 | 3.0.0 |
|---|---|---|
| Server started with `--readonly` (a typo for `--read-only`), then `write_file` | starts with a warning that it can't find a directory called `--readonly`, and **writes the file** | doesn't start: `Unknown option "--readonly"` |
| `edit_file` apple -> pear with `dry_run: true` (the tool's name is `dryRun`) | **the file is changed** to pear | refused: `Unrecognized argument "dry_run" (accepted: path, edits, dryRun)`, file unchanged |
| `edit_file` with `dryRun: true` | file unchanged | file unchanged, and the answer now starts `Dry run: the file was not changed` |
| `read_media_file` on a 4 MiB .png | read | refused, limit 3.50 MB |

The 3.0.0 README says all four: unknown options stop the server, unknown arguments are refused ("Up to 2.6.0 such an argument was ignored, so `dry_run: true` made a real edit"), the first line of an edit's answer, and the media limit.

## What stayed the same

| Case | 2.6.0 and 3.0.0 |
|---|---|
| Tools, normal / `--read-only` | 18 / 10, the same names |
| `delete_file` from a client that can't ask | refused, file still there |
| the same with `--allow-unconfirmed-delete` | deleted |
| `read_text_file` of an 8 MiB file, first 3 lines | read |
| the same file whole | refused, limit 4.00 MB |

So what our lab of 20 December showed on 2.5.0 still holds: the delete needs a yes, and only a server setting lets a client that can't ask delete.

The official Git server, `mcp-server-git` 2027.1.1 (PyPI, 1 January 2027, 21:24 UTC) against 2026.12.25: 15 tools on both, and none of the four made-up secrets in a repo's remote settings came back.

## What to do
- If you start the file server with options, start it once after the update. A typo that 2.6.0 skipped now stops it, and the error names the option.
- If your client or script sends `dry_run`, it has been making real edits. Send `dryRun`.

Not tested: Claude Code, Claude Desktop, macOS, Windows, resources/read, and the Streamable HTTP transport.
