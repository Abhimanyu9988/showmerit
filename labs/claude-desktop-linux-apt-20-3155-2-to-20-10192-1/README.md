# Claude Desktop on Ubuntu: `apt upgrade` from 20.3155.2 to 20.10192.1

31 December 2026, two machines, same results: https://github.com/Abhimanyu9988/showmerit/actions/runs/52912705579

This follows our 29 December lab (`labs/claude-desktop-linux-apt-upgrade-20-3155-2` on branch `lab/launch-2026-12-29-claude-desktop-linux-update`), which ended on 20.3155.2, the version Anthropic's article [Removing a fraud prevention test from Claude](https://support.claude.com/en/articles/19289096-removing-a-fraud-prevention-test-from-claude) names for the stable channel. On 30 December Anthropic's stable apt repository moved on to 20.10192.0 (00:42 UTC) and 20.10192.1 (06:02 UTC). We found no release notes for these versions.

In a clean `ubuntu:24.04` container we set up Anthropic's apt repository exactly as [Anthropic's Linux install page](https://code.claude.com/docs/en/desktop-linux) says, installed 20.3155.2 and ran `apt update && apt upgrade`. The app was installed only: never started, never signed in. We compared file names, sizes and versions, nothing else.

| Step | Result |
|---|---|
| Signing key from downloads.claude.ai | fingerprint `31DDDE24DDFAB679F42D7BD2BAA929FF1A7ECACE`, the one the install page names |
| Newest version in the stable repository | 20.10192.1 (apt's candidate) |
| Installed before the upgrade | 20.3155.2 |
| `apt update && apt upgrade` | exit 0 |
| Installed after the upgrade | **20.10192.1** |
| sha256 of both `.deb` files | match the repository's signed index (pinned in `inside.sh`) |
| Files the package installs | 142 in both versions, same names |
| Files inside `app.asar` | 2,101 in 20.3155.2, 2,235 in 20.10192.1 |
| Names inside `app.asar` gone, build hashes taken out | none |
| Names inside `app.asar` new, build hashes taken out | 90: 72 font files and 7 font licences (`resources/frame/runtime/_runtime/`), 8 runtime scripts, 3 contract files (0.2.112, 0.2.113, 0.2.114) |
| File paths containing "glisten", "summit" or "sift" | **none, in either version** (package and `app.asar`) |
| Changed native module | `claude-native-binding.node` |

A new build gives most files inside `app.asar` a new hashed name (`index.chunk-xxxxxxxx.js`, `name-AbCd1234.js`, `name.0123456789abcdef.woff2`), so 1,506 names look "gone" and 1,640 "new" although they are the same files renamed. `asar_norm.py` takes those hashes out before comparing; the 90 new names that are left are listed in `evidence/run1/asar-names-new-hashes-out.txt`. The 8 new runtime scripts are `_chunk_loader`, `_indexed_db`, `_indexed_db_worker`, `_popup`, `_routes`, `_server_undo`, `_webkit_storage` and `scratch`.

## What it means
- **On Ubuntu, the usual update command brings the newest stable version.** `apt upgrade` moved Claude Desktop from 20.3155.2 to 20.10192.1.
- **To see your version:** `dpkg-query -W -f='${Version}\n' claude-desktop`.
- **Nothing that was in 20.3155.2 is gone by name; what's new is mostly fonts.**
- **On the question asked on Hacker News (31 December) about a "Glistening Summit" module or a Sift script:** no file path in either version contains those words. A file name says nothing about the code inside a file: code can sit in a bundled chunk under any name, and we didn't open or read any file. So this lab doesn't show whether such code is there or not, only that no file is named after it.

## Not tested
macOS, Windows, the iOS and Android apps, the "latest" and "staggered" channels, 20.10192.0, arm64 (the runner is x86_64), starting the app or signing in, and what any file does. Cowork's recommended packages (QEMU) were left out with `--no-install-recommends`. `apt upgrade` also updates Ubuntu packages of the image, as it would on any machine.

## Files
`check.sh` starts the container, `inside.sh` does the steps, `asar_list.py` lists the files in `app.asar` from its header (no extra tool), `asar_norm.py` takes build hashes out of the names. `evidence/run1` and `evidence/run2` are whole, from the run's artifacts, and byte for byte the same except `when.txt` (times). They hold both versions' full file lists (`asar-list-*.txt`, `package-files-*.txt`).
