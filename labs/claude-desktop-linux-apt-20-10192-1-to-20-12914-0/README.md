# Claude Desktop on Ubuntu: `apt upgrade` from 20.10192.1 to 20.12914.0

1 January 2027, two machines, same results: https://github.com/Abhimanyu9988/showmerit/actions/runs/53097352795

This follows our 31 December lab (`labs/claude-desktop-linux-apt-20-3155-2-to-20-10192-1` on branch `lab/launch-2026-12-31-claude-desktop-20-10192-1`), which ended on 20.10192.1. On 31 December 2026 at 18:16 UTC Anthropic's stable apt repository added 20.12914.0 (signed index dated 31 Dec 18:16:06 UTC). We found no release notes for it.

Same scripts, same `ubuntu:24.04` image digest (`sha256:541f4bc6…`) and same steps as last time; only the two versions and their sha256 pins changed. In a clean container we set up Anthropic's apt repository exactly as [Anthropic's Linux install page](https://code.claude.com/docs/en/desktop-linux) says, installed 20.10192.1 and ran `apt update && apt upgrade`. The app was installed only: never started, never signed in. We compared file names, sizes and versions, nothing else.

| Step | Result |
|---|---|
| Signing key from downloads.claude.ai | fingerprint `31DDDE24DDFAB679F42D7BD2BAA929FF1A7ECACE`, the one the install page names |
| Newest version in the stable repository | 20.12914.0 (apt's candidate) |
| Installed before the upgrade | 20.10192.1 |
| `apt update && apt upgrade` | exit 0 |
| Installed after the upgrade | **20.12914.0** |
| sha256 of both `.deb` files | match the repository's signed index (pinned in `inside.sh`) |
| Files the package installs | 142 in both versions, same names |
| Files inside `app.asar` | 2,235 in 20.10192.1, 2,265 in 20.12914.0 |
| Names inside `app.asar` gone / new, build hashes taken out | **none / none** |
| Where the 30 extra files are | bundler chunks: 993 → 1,010 in `/.vite/build`, 529 → 542 in `/compile-cache/launch-chunks` |
| File paths containing "glisten", "summit" or "sift" | **none, in either version** (package and `app.asar`) |
| Native modules outside `app.asar` (`claude-native-binding.node`, `pty.node`) | the same sha256 in both versions |

A new build gives most files inside `app.asar` a new hashed name, so 1,542 names look "gone" and 1,572 "new" although almost all are the same files renamed. `asar_norm.py` takes those hashes out before comparing, and after that no name is gone and none is new. The 30 extra files are more bundler chunks of the kind already there; a chunk's name says nothing about what is in it.

## What it means
- **On Ubuntu, the usual update command brings the newest stable version.** `apt upgrade` moved Claude Desktop from 20.10192.1 to 20.12914.0.
- **To see your version:** `dpkg-query -W -f='${Version}\n' claude-desktop`.
- **By file names, this is a small build:** nothing gone, nothing new by name, the native modules unchanged, 30 more code chunks.
- **On the questions asked on Hacker News (31 December) about a "Glistening Summit" module, a Sift script and chat titles sent to Sift:** no file path in either version contains those words. A file name says nothing about the code inside a file, and we didn't open, read or run any file, so this lab can't show whether such code is there or what the app sends.

## Not tested
macOS, Windows, the iOS and Android apps, the "latest" and "staggered" channels, arm64 (the runner is x86_64), starting the app or signing in, network traffic, and what any file does. Cowork's recommended packages (QEMU) were left out with `--no-install-recommends`. `apt upgrade` also updates Ubuntu packages of the image, as it would on any machine.

## Files
`check.sh` starts the container, `inside.sh` does the steps, `asar_list.py` lists the files in `app.asar` from its header (no extra tool), `asar_norm.py` takes build hashes out of the names. `evidence/run1` and `evidence/run2` are whole, from the run's artifacts, and byte for byte the same except `when.txt` (times).
