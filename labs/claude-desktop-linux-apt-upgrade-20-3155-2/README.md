# Claude Desktop on Ubuntu: does `apt upgrade` bring 20.3155.2?

29 December 2026, two machines, same results: https://github.com/Abhimanyu9988/showmerit/actions/runs/52451959206

On 29 December 2026 Anthropic published [Removing a fraud prevention test from Claude](https://support.claude.com/en/articles/19289096-removing-a-fraud-prevention-test-from-claude). It says the test ran in Claude Desktop from 15 to 27 December on fewer than 10% of Free, Pro, Max and Ultra accounts, that it is turned off for everyone, and that updating removes the inactive code: version 20.3155.2 on the stable channel (the default). Linux users who installed with apt are told to run `sudo apt update && sudo apt upgrade`.

We checked that one command. In a clean `ubuntu:24.04` container we set up Anthropic's apt repository exactly as [Anthropic's Linux install page](https://code.claude.com/docs/en/desktop-linux) says, installed the previous stable version, 20.3155.1, and then ran the upgrade. The app was installed only: never started, never signed in.

| Step | Result |
|---|---|
| Signing key from downloads.claude.ai | fingerprint `31DDDE24DDFAB679F42D7BD2BAA929FF1A7ECACE`, the one the install page names |
| Newest version in the stable repository | 20.3155.2 (apt's candidate) |
| Installed before the upgrade | 20.3155.1 |
| `apt update && apt upgrade` | exit 0 |
| Installed after the upgrade | **20.3155.2** |
| sha256 of both `.deb` files | match the repository's signed index (pinned in `inside.sh`) |
| Files the package installs | 142 in both versions, same names |
| Files inside `app.asar` | 2,103 in 20.3155.1, 2,101 in 20.3155.2 |
| Gone in 20.3155.2, bundler chunks left out | `resources/umber-finch.bin` |
| New in 20.3155.2, bundler chunks left out | none |
| Changed native module | `claude-native-binding.node` |

Bundler chunks (`index.chunk-xxxxxxxx.js`) get a new random name on every build, so most of the 1,387 "gone" and 1,385 "new" files inside `app.asar` are the same code under a new name: 1,481 chunks before, 1,480 after.

## What it means
- **On Ubuntu, Anthropic's command does what the article says.** `apt upgrade` moved Claude Desktop from 20.3155.1 to 20.3155.2, the version the article names for the stable channel.
- **To see your version:** `dpkg-query -W -f='${Version}\n' claude-desktop`. 20.3155.2 or later is the one the article names for the stable channel.
- **One file is gone.** 20.3155.1 has `resources/umber-finch.bin` inside `app.asar`, and 20.3155.2 doesn't. "Umber Finch" is the name used for the check in public discussion of it. We didn't open the file or read the app's code, so this lab doesn't say what it did.

## Not tested
macOS, Windows, the iOS and Android apps, the "latest" and "staggered" channels, arm64 (the runner is x86_64), starting the app or signing in, whether the test ever ran on Linux, and what any changed file does. Cowork's recommended packages (QEMU) were left out with `--no-install-recommends`. `apt upgrade` also updated a few Ubuntu packages of the image (dpkg, libc6, login, passwd), as it would on any machine.

## Files
`check.sh` starts the container, `inside.sh` does the steps, `asar_list.py` lists the files in `app.asar` from its header (no extra tool). `evidence/run1` and `evidence/run2`: every file is byte for byte the same except `when.txt` (times). The files were copied from the job logs, which cut each file at 20,000 bytes, so `asar-files-gone.txt` and `asar-files-new.txt` are cut; `results.tsv` is whole.
