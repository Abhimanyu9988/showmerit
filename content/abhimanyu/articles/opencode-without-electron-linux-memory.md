---
title: "How Much RAM Does OpenCode Desktop Save on Linux Without Electron?"
description: 'About 209 MiB less on the empty start screen. On 22 December 2026 the 2.6.6 Linux .deb used 552 to 563 MiB in all, a minute after the start and with no graphics card. 2.5.1, the last Electron release before 2.6, used 761 to 772.'
read_next: claude-fable-5-2-vs-opus-sonnet-haiku-8-devops-tasks
date: '2026-12-23'
author: Abhimanyu Bajaj
tags:
- opencode
- linux
- electron
- performance
lab_url: https://github.com/Abhimanyu9988/showmerit/tree/main/labs/opencode-2-6-native-desktop-vs-electron-linux
evidence_url: https://github.com/Abhimanyu9988/showmerit/tree/main/labs/opencode-2-6-native-desktop-vs-electron-linux/evidence/2026-12-22
laptop_text: Installs OpenCode 2.5.1 and 2.6.6 from their .deb files, starts each one three times and adds up the memory of
  every process it starts. Free, no sign-in and no model key. Needs an Ubuntu machine you can throw away, with sudo, Docker,
  curl, jq and python3; took about 20 minutes on a GitHub runner.
---

209 MiB less, on the empty start screen. OpenCode 2.6.6 averaged 559 MiB and 2.5.1, the last Electron release before 2.6, averaged 768. That's six starts of each on 22 December, three on each of two machines with no graphics card, a minute after the start, not signed in. Both came from the Linux amd64 `.deb`.

The window takes less than half of what it did. The background server, `opencode-cli`, didn't shrink at all, and in 2.6.6 it's bigger than the window:

```
$ for p in $(pgrep opencode); do echo "$(awk '/^Pss:/ {print int($2/1024)}' /proc/$p/smaps_rollup) MB  $(cat /proc/$p/comm)"; done 2>/dev/null | awk '{s+=$1; print} END {print s " MB  total"}'
202 MB  opencode
360 MB  opencode-cli
562 MB  total
```

In 2.6.6, `opencode` is the window. The same line on the other machine came to 551. On 2.5.1 you'll see several `ai.opencode` lines instead.

## Check yours

Run it as the user who started OpenCode:

```bash
for p in $(pgrep opencode); do echo "$(awk '/^Pss:/ {print int($2/1024)}' /proc/$p/smaps_rollup) MB  $(cat /proc/$p/comm)"; done 2>/dev/null | awk '{s+=$1; print} END {print s " MB  total"}'
```

This is PSS, so memory that processes share is split between them and counted once. The numbers are MiB, even where it prints MB. If something else on your machine has opencode in its name, `pgrep opencode` finds that too.

`ps` will show you more than that. It prints RSS, where shared memory counts again for every process, and the Electron version runs several:

```bash
ps -eo rss,comm | awk '/opencode/ {print int($1/1024) " MB  " $2}'
```

## No window at all?

Start `/usr/bin/opencode` from a terminal and read what it says. In clean Ubuntu 24.04, Ubuntu 26.04 and Debian 13 containers on X11, the 2.6.6 `.deb` showed nothing for 40 seconds and complained about `libxkbcommon-x11.so.0`. This fixed all three, on both machines:

```bash
sudo apt install libxkbcommon-x11-0
```

On 22 December the 2.6.6 `.deb` didn't list that package, so apt didn't pull it in. A normal desktop may have it already. I didn't try Wayland.

## Every start

| machine | version | start | window MiB | server MiB | total MiB |
|---|---|---|---|---|---|
| 1 | 2.5.1 | 1 | 430 | 339 | 769 |
| 1 | 2.5.1 | 2 | 433 | 337 | 770 |
| 1 | 2.5.1 | 3 | 431 | 339 | 770 |
| 1 | 2.6.6 | 1 | 202 | 361 | 563 |
| 1 | 2.6.6 | 2 | 195 | 362 | 557 |
| 1 | 2.6.6 | 3 | 204 | 356 | 560 |
| 2 | 2.5.1 | 1 | 429 | 335 | 764 |
| 2 | 2.5.1 | 2 | 432 | 340 | 772 |
| 2 | 2.5.1 | 3 | 430 | 331 | 761 |
| 2 | 2.6.6 | 1 | 194 | 358 | 552 |
| 2 | 2.6.6 | 2 | 199 | 361 | 560 |
| 2 | 2.6.6 | 3 | 198 | 362 | 560 |

The table comes from the lab's own count, which reads the app's control group (`cgroup.procs`) and rounds each part after adding. The one-liner cuts every process down to whole MiB first and leaves out helpers with another name, so it lands 1 to 6 MiB lower.

That's the empty start screen only. No session, long chat or plugins, and the CPU drew the window, because the machines have no graphics card. With one, the numbers can differ. I haven't tried Windows: the "as low as 40 MB CPU / 90 MB GPU" in [the release notes](https://opencode.ai/changelog/v2.6.0) is a Windows Task Manager reading, so it can't be compared with this Linux count. 2.6.7 came out on 22 December, after these runs, and I haven't measured it.

[What I ran](https://github.com/Abhimanyu9988/showmerit/tree/main/labs/opencode-2-6-native-desktop-vs-electron-linux). Claude helped with that and with this text.
