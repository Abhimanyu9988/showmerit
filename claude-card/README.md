# ShowMerit Claude card

Your card lives at `https://showmerit.com/claude/?u=<your GitHub username>`. It always shows the public commits Claude helped you write. This folder adds the rest, counted on your own computer.

## Claude Code plugin (recommended)

In Claude Code:

```
/plugin install showmerit-card --marketplace Abhimanyu9988/showmerit
```

After every session, a `SessionEnd` hook counts that session's tokens and updates your card in the background. It keeps a tally in `~/.showmerit/claude-ledger.json`, so your history stays even after Claude Code deletes transcripts older than `cleanupPeriodDays` (30 days by default). The first run also counts every transcript already on the computer.

## Your claude.ai chats

Export your data from claude.ai (web or Claude Desktop): Settings > Privacy > Export data, then download the zip from the email. Then in Claude Code run `/showmerit-card:card export`, or:

```
npx -y github:Abhimanyu9988/showmerit#claude-card --export
```

It finds the newest export zip in Downloads (or pass its path after `--export`) and counts the messages you sent each day. It reads only each message's sender and time.

## Without the plugin

```
npx -y github:Abhimanyu9988/showmerit#claude-card
```

Options: `--yes` publishes without asking, `--local` only saves the file in the current folder.

## What is shared

Per day: Claude Code tokens and sessions, and messages you sent in claude.ai. Nothing else: no prompts, replies, code, file names, project names or models. It's published as a public gist named `showmerit-claude.json` through the GitHub CLI (`gh`), so this code never handles a token. The numbers are self-reported, and the card says so.

No dependencies. Needs Node.js 18 or later.

This folder is copied to the `claude-card` branch on every change, which is what `npx` runs. The plugin installs from this folder through `.claude-plugin/marketplace.json` at the repository root.
