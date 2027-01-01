# Claude Desktop on Ubuntu: `apt upgrade` from 20.10192.1 to 20.12914.0

Follow-up of our 31 December lab (`labs/claude-desktop-linux-apt-20-3155-2-to-20-10192-1`, branch `lab/launch-2026-12-31-claude-desktop-20-10192-1`). On 31 December 2026 at 18:16 UTC Anthropic's stable apt repository added 20.12914.0. We found no release notes for it.

Same scripts, same `ubuntu:24.04` image digest, same steps as last time; only the two versions and their sha256 pins changed. The app is installed only: never started, never signed in. File names, sizes and versions only.

Run: `bash check.sh` (needs Docker). Results and the two runs: added after the runs.
