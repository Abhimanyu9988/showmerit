# OpenCode 2.6 without Electron: what does it use on Linux?

OpenCode's desktop app moved from Electron to a native one in 2.6.0 (17 December 2026). The release notes say "as low as 40 MB
CPU / 90 MB GPU in Windows Task Manager, and up to 40% smaller installers": https://opencode.ai/changelog/v2.6.0

`bash check.sh` installs 2.5.1, the last Electron release, and then the newest release on the day (it looks it up and
writes the answer in `results.tsv`), from OpenCode's own `.deb` files. It starts each one three times with an empty home
folder and, after 60 seconds, adds up the memory of every process the app started. It also tries the new `.deb` in clean
containers. No sign-in, no model key, no prompt is sent. It needs an Ubuntu machine you can throw away, with sudo, Docker,
curl, jq and python3. It takes about 20 minutes.

## Result, 22 December 2026 (newest run)
Two machines, three starts each, `results.tsv` identical on both: https://github.com/Abhimanyu9988/showmerit/actions/runs/51015974613
(lab commit 596a2c5). 2.6.6 (20 December) was still the newest release.

| Memory after 60 s, MB (PSS) | 2.5.1, Electron | 2.6.6 |
|---|---|---|
| Window | 429 to 433, in 8 processes | 194 to 204, in 1 process |
| Server next to it, `opencode-cli serve` | 331 to 340 | 356 to 362 |
| Both | 761 to 772 (average 768) | 552 to 563 (average 559) |

Left alone for another 200 seconds, the window of 2.6.6 stayed at 199 and 204 MB, and the server went down to 342 and 347.

## How the memory is measured, and why `ps` shows more
The lab adds up PSS for every process in the app's own group (`/proc/<pid>/smaps_rollup`). PSS divides memory that
processes share between them, so a total counts it once. You get the same measure yourself with this line, run as the
user who started OpenCode:

```bash
for p in $(pgrep opencode); do echo "$(awk '/^Pss:/ {print int($2/1024)}' /proc/$p/smaps_rollup) MB  $(cat /proc/$p/comm)"; done 2>/dev/null | awk '{s+=$1; print} END {print s " MB  total"}'
```

The lab ran it a minute after the first start (`reader-pss-*.txt`): 562 and 551 MB total for 2.6.6, 764 and 758 for 2.5.1.
The lab's own totals for those same starts were 563 and 552, 769 and 764. The line rounds each process down and leaves out
Electron's crash reporter (about 2 MB), which isn't called opencode.

`ps -eo rss,comm` (`reader-ps-*.txt`) shows RSS, which counts shared memory again for every process. For 2.6.6 that's
close, 212 + 364 and 203 + 361 MB, because its two processes share little. For 2.5.1 the eight lines add up to 1,109 and
1,105 MB, because Electron's processes share a lot. So `ps` totals are higher than the lab's, most of all for 2.5.1.

## The package the `.deb` leaves out
In clean Ubuntu 24.04, Ubuntu 26.04 and Debian 13 containers, `apt install ./file.deb` worked, but no window came up in 40
seconds. The app says why itself: "libxkbcommon-x11.so.0 could not be loaded; X11 needs it (Debian and Ubuntu: the
libxkbcommon-x11-0 package)". After `apt install libxkbcommon-x11-0` the window opened, in all three, on both machines. The
2.6.6 `.deb` still doesn't name that package in its Depends line on 22 December (`deb-2.6.6.txt`).

## Disk, amd64 `.deb`

| | 2.5.1 | 2.6.6 |
|---|---|---|
| Download | 261.7 MB | 162.2 MB, 38% smaller |
| Unpacked | 827.3 MB | 481.9 MB |
| In the home folder about 80 seconds after the first start (`du`) | 423 MiB, 162 MB of it an update waiting to be installed | 619 MiB, most of it a browser engine and the server |

## Earlier runs
- 20 December, 2.6.6: https://github.com/Abhimanyu9988/showmerit/actions/runs/50626336970 , `evidence/2026-12-20`. Window 425 to 432 and 194 to 200, server 328 to 335 and 351 to 358, together 754 to 766 and 548 to 553.
- 18 December, 2.6.4: https://github.com/Abhimanyu9988/showmerit/actions/runs/50310722606 , `evidence/2026-12-18`.

## Windows: OpenCode's own figure, not tested here
OpenCode's release notes for 2.6.0 (17 December 2026) say "as low as 40 MB CPU / 90 MB GPU in Windows Task Manager":
https://opencode.ai/changelog/v2.6.0 . That is a Windows reading in Task Manager. This lab measures only Linux, so it
neither confirms nor contradicts it.

## What this doesn't say
- Nothing about Windows or macOS, so it doesn't test the 40 MB CPU / 90 MB GPU.
- The runners have no graphics card, so the window is drawn by the CPU. With one, the numbers can differ.
- Empty start screen only. No session, no long chat, no plugins turned on.
- Wayland wasn't tried, and a desktop may have the missing package already.
- "Up to 100x faster" wasn't tested.
