# Build your first Claude Code plugin

This is the starter for the free online session on Thursday 14 January 2027. In 45 minutes you build **session-diary**, a small plugin that writes one line about every Claude Code session and reads your day back to you.

ShowMerit runs this session. It's independent and not an Anthropic event.

## Before you come

- Claude Code, installed and signed in
- Node.js 18 or later (`node --version` shows yours)
- Git

Get the starter:

```
git clone --depth 1 https://github.com/Abhimanyu9988/showmerit
cd showmerit/workshops/first-claude-code-plugin
```

## What we build

| Minutes | Step | File |
| --- | --- | --- |
| 10 | Name the plugin and load it | `session-diary/.claude-plugin/plugin.json` |
| 15 | Save a line when a session ends | `session-diary/hooks/hooks.json` and `session-diary/diary.mjs` |
| 10 | Add a command that reads it back | `session-diary/skills/today/SKILL.md` |
| 10 | Share it, then questions | `.claude-plugin/marketplace.json` |

### 1. Load it

```
claude plugin validate ./session-diary
claude --plugin-dir ./session-diary
```

### 2. Save a line when a session ends

Ask Claude to do something small, like "create hello.txt and say hi in it". Then type `/exit`. Claude Code runs the hook, and the hook adds a line to your diary:

```
cat ~/.session-diary/diary.jsonl
```

### 3. Read it back

Start again with `claude --plugin-dir ./session-diary` and type:

```
/session-diary:today
```

If you change a file while Claude Code is open, type `/reload-plugins`.

### 4. Share it

`.claude-plugin/marketplace.json` turns this folder into a marketplace, so people can install your plugin by name. Try it on your own computer first:

```
claude plugin marketplace add ./
claude plugin install session-diary@plugin-starter
```

Put the folder at the top of your own GitHub repo, and other people can add it the same way.

## Make it yours

- Count how many files you edited
- Add a `week` command next to `today`
- Save which git branch you were on

## What it saves

The folder name, the start and end times, and how often each tool ran. It all stays in `~/.session-diary` on your computer. Your prompts, Claude's replies and your code never go in.

A SessionEnd hook gets about 1.5 seconds, so keep yours quick.

Run the tests with `node test.mjs`. MIT license.
