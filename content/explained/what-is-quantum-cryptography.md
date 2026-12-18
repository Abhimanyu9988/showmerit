---
title: 'What Is Quantum Cryptography? Explained Simply (and Post-Quantum Too)'
question: What is quantum cryptography?
answer: Quantum cryptography uses the rules of quantum physics to protect messages. One early kind sends the secret key as tiny particles of light. In theory, if a spy copies the key on the way, it is destroyed and both sides know.
description: 'What is quantum cryptography? In plain words: how a secret key can travel as light, why copying it breaks it, its limits, and how it differs from post-quantum cryptography, the kind already in iMessage.'
date: '2026-12-17'
video: 63RElB5yCrk
video_title: What is Quantum Cryptography? Explained Simply
video_date: '2026-12-17'
sources:
- title: NIST, "What Is Quantum Cryptography?"
  url: https://www.nist.gov/cybersecurity-and-privacy/what-quantum-cryptography
- title: Google Chrome Security Team, "Keeping HTTPS Connections Safe in Chrome"
  url: https://blog.google/security/keeping-https-connections-safe-in-chrome/
- title: Apple Platform Security, "Quantum-secure cryptography in Apple operating systems"
  url: https://support.apple.com/guide/security/quantum-secure-cryptography-apple-devices-secc7c82e533/web
related:
- aws-emulator-docker-compose-service-name-tls
---

## How does quantum cryptography work?

To lock a message, both sides need the same secret key. One early kind of quantum cryptography, called quantum key distribution, sends that key as single particles of light, called photons. Each one can stand for a 0 or a 1. Think of a soap bubble: touch it, and it pops. In theory, anyone who tries to copy the key on its way destroys it, and that warns the sender and the receiver.

## Has quantum cryptography been used for real?

Yes. In 2004, Austrian scientists used it to set up a secure connection for a transfer of funds from a bank to Vienna City Hall.

## Is quantum cryptography unbreakable?

No. NIST, the US standards institute, says these systems "still have technological and theoretical loopholes", and that some could let a spy read messages. No device works perfectly, and a spy can use those flaws to avoid being noticed.

## What is the difference between quantum and post-quantum cryptography?

Quantum cryptography uses quantum physics and special devices, such as sensors that can record single particles of light. Post-quantum cryptography is new math that runs on the normal computers we already have. It is made to resist future quantum computers, which could break many of today's codes.

## Why is post-quantum cryptography in the news?

On 3 December 2026, Google's Chrome security team said it is working to move the web to post-quantum cryptography "at a further accelerated pace".

## Is post-quantum cryptography already on my phone?

It may be. Apple put it in iMessage, starting with iOS 17.4. It also added quantum-secure encryption for web connections in iOS 26, which works when the website's server supports it too.

## What should I do now?

Stay calm, and keep your phone and your browser updated. Apple delivered these protections in system updates.

Read next: [Can a wallet app catch a swapped Bitcoin address?](/explained/can-a-wallet-app-catch-a-swapped-bitcoin-address/)
