---
title: 'Can a Wallet App Catch a Swapped Bitcoin Address? Explained Simply'
question: Can a wallet app catch a swapped Bitcoin address?
answer: It can, if you copied the address inside that same app, because then the app can compare what you copied with what gets pasted. Not every wallet app does this, so either way, check every character before you send.
description: 'Can a wallet app catch a swapped Bitcoin address? How clipboard malware swaps an address, what an app can compare, what Opera Paste Protection and a hardware wallet screen do, and what you still have to check.'
date: '2026-12-16'
video: rZXk48p6S0s
video_title: Can a Wallet App Catch a Swapped Bitcoin Address?
video_date: '2026-12-16'
sources:
- title: Microsoft Security Blog, "In hot pursuit of 'cryware'" (17 May 2022)
  url: https://microsoft.com/en-us/security/blog/2022/05/17/in-hot-pursuit-of-cryware-defending-hot-wallets-from-attacks
- title: Microsoft Security Blog on a crypto clipper (17 June 2026)
  url: https://microsoft.com/en-us/security/blog/2026/06/17/crypto-clipper-uses-tor-worm-like-propagation-for-persistence-control
- title: Opera blog, "Opera 84" (February 2022)
  url: https://blogs.opera.com/desktop/2022/02/opera-84/
- title: Trezor, "Trusted Display"
  url: https://trezor.io/learn/basics/what-is-a-trusted-display
---

## How does a Bitcoin address get swapped?

Some malware watches your clipboard, the place where copied text waits. When it sees something that looks like a wallet address, it can replace it with the attacker's address. In June 2026 Microsoft described malware that, for some Bitcoin addresses, picks a replacement with the same first two characters. That makes it easy to miss at a quick glance.

## How can an app catch the swap?

If you copy an address inside an app, the app knows what you copied. When you paste, it can compare the two. If they differ, it can stop and warn you. Not every wallet app does this, so don't assume yours does.

## Does anything do this today?

Opera's web browser does something similar. It added Paste Protection in Opera 84, in February 2022. When you copy sensitive data in Opera, it watches that data for some time or until you paste it, and shows a warning if another application changes it.

## Does a hardware wallet protect me from a swapped address?

It helps, but you still have to look. Trezor explains that malware on your computer or phone can't change what the device's own screen shows. Compare the address on that screen with the one you meant to use. The device can't tell whether an address someone gave you is the right one.

## What should I check before I send?

Check every character, not just the start and the end. Reading the address in groups of four makes that easier.

Read next: [What is quantum cryptography?](/explained/what-is-quantum-cryptography/)
