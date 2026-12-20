---
title: "OpenCode Without Electron: 760 MB Down to 550 on Linux"
description: 'OpenCode 2.6.6 on Linux: about 200 MB for the window, 350 for its server. Measured on the empty start screen, no graphics card. How to check yours.'
read_next: claude-fable-5-2-vs-opus-sonnet-haiku-8-devops-tasks
date: '2026-12-23'
author: Abhimanyu Bajaj
tags:
- opencode
- linux
- electron
- performance
lab_url: https://github.com/Abhimanyu9988/showmerit/tree/main/labs/opencode-2-6-native-desktop-vs-electron-linux
evidence_url: https://github.com/Abhimanyu9988/showmerit/tree/main/labs/opencode-2-6-native-desktop-vs-electron-linux/evidence/2026-12-20
laptop_text: Installs OpenCode 2.5.1 and 2.6.6 from their .deb files, starts each one three times and adds up the memory of
  every process it starts. Free, no sign-in and no model key. Needs an Ubuntu machine you can throw away, with sudo, Docker,
  curl, jq and python3; took about 20 minutes on a GitHub runner.
---

OpenCode's desktop app dropped Electron in 2.6, and if yours shows over 500 MB on Linux, look for `opencode-cli`. That's its background server, and it's bigger than the window now.

```bash
ps -eo rss,comm | awk '/opencode/ {print int($1/1024) " MB  " $2}'
```

On 2.6.6 I get about 200 for the window and 350 for the server, a minute after the start, nothing open and not signed in. In 2.5.1, the last one with Electron, the window was about 430 and the server 330. So all of it together went from about 760 MB to 550. The window lost about 230, and the server grew a little.

The line finds everything with opencode in its name, not only the desktop app. For 2.5.1 it adds up to about 1,100 MB, because `ps` counts the memory Electron's processes share again for each of them. My 760 counts it once.

The "as low as 40 MB CPU / 90 MB GPU" in [the release notes](https://opencode.ai/changelog/v2.6.0) is from Windows Task Manager. I haven't tried Windows, or a long session, and the machines I used have no graphics card.

If you installed the `.deb` and no window comes up at all, start `/usr/bin/opencode` from a terminal. In clean Ubuntu 24.04, 26.04 and Debian 13 containers it told me `libxkbcommon-x11.so.0` couldn't be loaded, and this got me the window:

```bash
sudo apt install libxkbcommon-x11-0
```

The `.deb` doesn't list that package, so apt doesn't bring it. A normal desktop may well have it already. That was on X11, I didn't try Wayland.

[What I ran](https://github.com/Abhimanyu9988/showmerit/tree/main/labs/opencode-2-6-native-desktop-vs-electron-linux). Claude helped with that and with this text.
