# OpenCode 2.6 without Electron: what does it use on Linux?

OpenCode's desktop app moved from Electron to a native one in 2.6.0 (17 December 2026). The release notes say "as low as 40 MB
CPU / 90 MB GPU in Windows Task Manager, and up to 40% smaller installers": https://opencode.ai/changelog/v2.6.0

`bash check.sh` installs 2.5.1, the last Electron release, and then 2.6.6, the newest on 20 December 2026, from OpenCode's own
`.deb` files. It starts each one three times with an empty home folder and, after 60 seconds, adds up the memory of every
process the app started. It also tries the new `.deb` in clean containers. No sign-in, no model key, no prompt is sent. It
needs an Ubuntu machine you can throw away, with sudo, Docker, curl, jq and python3. It took about 23 minutes.

## Result, 20 December 2026
Two machines, three starts each, `results.tsv` identical on both: https://github.com/Abhimanyu9988/showmerit/actions/runs/50626336970

| Memory after 60 s, MB (PSS) | 2.5.1, Electron | 2.6.6 |
|---|---|---|
| Window | 425 to 432, in 8 processes | 194 to 200, in 1 process |
| Server next to it, `opencode-cli serve` | 328 to 335 | 351 to 358 |
| Both | 754 to 766 | 548 to 553 |

PSS divides memory that processes share between them. `ps` shows RSS, which counts shared memory once for every process, so the
lines of 2.5.1 can't be added up there (`reader-ps-2.5.1.txt`).

Left alone for another 200 seconds, the window of 2.6.6 stayed at 194 and 195 MB, and the server went from 358 to 344.

**The `.deb` doesn't install everything the window needs on X11.** In clean Ubuntu 24.04, Ubuntu 26.04 and Debian 13
containers, `apt install ./file.deb` worked, but no window came up in 40 seconds. The app says why itself: "libxkbcommon-x11.so.0
could not be loaded; X11 needs it (Debian and Ubuntu: the libxkbcommon-x11-0 package)". After
`apt install libxkbcommon-x11-0` the window opened, in all three, on both machines. The `.deb` doesn't name that package.

Disk, for the amd64 `.deb`:

| | 2.5.1 | 2.6.6 |
|---|---|---|
| Download | 261.7 MB | 162.2 MB, 38% smaller |
| Unpacked | 827.3 MB | 481.9 MB |
| In the home folder about two minutes after the first start (`du`) | 423 MiB, 162 MB of it an update waiting to be installed | 619 MiB, most of it a browser engine and the server |

2.6.4 gave nearly the same numbers on 18 December, in `evidence/2026-12-18`.

## What this doesn't say
- Nothing about Windows or macOS, so it doesn't test the 40 MB.
- The runners have no graphics card, so the window is drawn by the CPU. With one, the numbers can differ.
- Empty start screen only. No session, no long chat, no plugins turned on.
- Wayland wasn't tried, and a desktop may have the missing package already.
- "Up to 100x faster" wasn't tested.
