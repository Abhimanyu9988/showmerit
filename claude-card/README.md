# ShowMerit Claude card

Show what you build with Claude Code, like a GitHub contribution graph. Your card lives at `https://showmerit.com/claude/?u=<your GitHub username>`.

Run this on the computer where you use Claude Code:

```
npx -y github:Abhimanyu9988/showmerit#claude-card
```

It reads Claude Code's local logs with [ccusage](https://github.com/ryoppippi/ccusage), then publishes a public gist named `showmerit-claude.json` through the GitHub CLI (`gh`). Run it again any time to update the card.

What it shares: daily token totals and model names. Nothing else: no prompts, code, file names or project names.

Options: `--yes` publishes without asking. `--local` only saves the file in the current folder.

The numbers are self-reported: anyone can edit their own gist. The card says so.

This folder is copied to the `claude-card` branch on every change, which is what `npx` runs.
