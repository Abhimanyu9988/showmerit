# Which desktop apps have the fix for the JSON.parse bug (CVE-2026-143945)?

19 December 2026, started 18:06 UTC, two machines, same results: https://github.com/Abhimanyu9988/showmerit/actions/runs/50521321358

The bug sits in V8, the JavaScript engine. Desktop apps built with Electron bring their own copy of V8, so updating Node.js doesn't change them. We downloaded each app from its maker and read which Electron is inside. Nothing was attacked, and no exploit code was run.

| App, newest version on 19 Dec | Electron inside | Has the V8 fix |
|---|---|---|
| VS Code 1.151.1 | 43.8.13, Microsoft's own build 16373930 | **yes** |
| VS Code 1.151.0 | 43.8.13, Microsoft's own build 16141353 | no |
| Signal 8.39.3 | 45.8.2 | **yes** |
| Cursor 3.35.11 | 43.8.9 | not yet |
| Windsurf 3.17.22 | 43.8.8 | not yet |
| VSCodium 1.143.17232 (28 Oct) | 43.7.7 | not yet |
| Obsidian 1.15.1 | 43.8.9 | not yet |
| 1Password, package of 15 Dec | 43.8.13 | not yet |
| Bitwarden 2026.11.2 | 45.4.1 | not yet |
| GitHub Desktop 4.0.1 (Mac) | 44.11.2 | not yet |
| Docker Desktop, package of 16 Dec | 44.9.1 | not yet |
| Notion 7.48.0 (Mac) | 45.3.1 | not yet |
| Figma, package of 17 Dec (Mac) | 45.8.0 | not yet |
| Joplin 3.7.24 | 42.11.18 | not yet, and no Electron 42 release has it |
| Postman, package of 18 Dec | 38.8.6, own build | not known, its V8 is older |

Electron's releases with the fix are 45.8.2, 44.13.3 and 43.10.1, all of 18 December. "Not yet" means the fix isn't in that package. It doesn't mean that somebody can attack the app: we didn't test that.

## How we know
- **Electron:** the V8 patch `c00d450dc609` is listed in the source of those three releases and not in the release before each. Their release notes don't mention it. The notes of 44.13.3 and 43.10.1 are empty.
- **VS Code:** the Electron number is the same in 1.151.0 and 1.151.1. The source of 1.151.1 changes only version numbers and Microsoft's Electron build number, in a commit called "fix: cherry-pick c00d450dc609 from v8". So the Electron number alone gives the wrong answer here.
- **The other apps marked "not yet":** the Electron file inside has the same build ID as the official release of that version, so it's that build and not a patched one.
- **Is the old code in there?** In V8 14.6 to 15.6 (Electron 41 to 45) the parser lines we compared are the same as in Node.js 26.15.0, which has the bug. Node.js 24 and Electron 38 and 40 differ, so for those this table says nothing.

## Not tested
Whether the bug can be triggered in any of these apps. Windows packages. Discord and Claude's desktop app, whose packages couldn't be read this way. Slack, Teams, Zoom and Webex weren't looked at.

`check.sh` is the whole lab, `evidence/run1` and `evidence/run2` the results. The two `log.txt` files are cut off at 20,000 characters; the tables are complete.
