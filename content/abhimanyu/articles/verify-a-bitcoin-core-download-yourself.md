---
title: 'Verify a Bitcoin Core Download Yourself: 3 Fakes, SHA256SUMS and GPG, and the Check That Caught Each One'
description: I downloaded Bitcoin Core 31.1, checked its hash and signatures, then made three fakes. A changed byte still
  showed 11 good signatures; an edited checksum list passed the hash check; a fake key named "Bitcoin Core" got a Good
  signature. Each fake was caught by a different check.
date: '2026-12-09'
linkedin_date: '2026-12-09'
author: Abhimanyu Bajaj
tags:
- bitcoin
- security
- supply-chain
lab_url: https://github.com/Abhimanyu9988/showmerit/tree/main/labs/verify-a-bitcoin-core-download-yourself
evidence_url: https://github.com/Abhimanyu9988/showmerit/tree/main/labs/verify-a-bitcoin-core-download-yourself/evidence
keep_share_image: true
laptop_text: Downloads Bitcoin Core 31.1 and its signature files inside a throwaway Debian container, verifies them, then
  makes and checks three fakes. Free, needs only Docker; on a GitHub runner the downloads and checks took about 10 seconds, plus the
  container setup. Nothing is installed or run.
linkedin: 'I changed one byte in a real Bitcoin Core download.

  The signature check still said: 11 good signatures.


  That isn''t a bug. The signatures protect the checksum list, not the file. You need both checks, and one more.


  I checked Bitcoin Core 31.1 with its SHA256SUMS file and the builders'' signatures, then made three fakes:


  → One byte changed: the hash check said FAILED. The signatures still said 11 good.

  → Fake file + a checksum list edited to match: the hash check said OK. The signature check said BAD.

  → The edited list signed with a new key I named "Bitcoin Core (release signing key)": once its key was imported,
  gpg printed "Good signature". Only the fingerprint gave it away: it''s not one of the builders'' keys.


  Three fakes, three different checks that caught them:

  1. the SHA-256 hash of the file

  2. the signatures on the checksum list

  3. who made those signatures


  Skip any one and one of these fakes gets through.


  One command reruns all of it in a throwaway container, nothing installed:

  https://showmerit.com/abhimanyu/articles/verify-a-bitcoin-core-download-yourself/


  Do you check signatures, or just the hash?


  I work at Splunk, part of Cisco. Views are my own.


  #Bitcoin #Security #SupplyChainSecurity #showmerit'
---

Bitcoin Core's download page asks you to check two things before you run it: that the file's SHA-256 hash is in the
release's checksum list (`SHA256SUMS`), and that the list is signed by people you trust (`SHA256SUMS.asc`). I did that
for Bitcoin Core 31.1, then made three fakes and ran the same checks on each.

The surprise: every check let at least one fake through. A file with one byte changed still showed **11 good
signatures**, because the signatures cover the checksum list, not the file. A checksum list edited to match the fake
passed the hash check. And a list signed with a brand-new key I named "Bitcoin Core (release signing key)" got
`Good signature` from gpg once its key was imported. Each fake was caught by exactly one check.

**TL;DR**
- **The hash check** catches a changed file, but not a changed checksum list.
- **The signature check** catches a changed checksum list, but says nothing about the file itself.
- **"Good signature" isn't enough**: check that the signing keys belong to the people who build Bitcoin Core (the
  `guix.sigs` repository lists them). All 11 real signatures did; the fake key didn't.

## Why there are two files

A release comes with three downloads ([bitcoincore.org](https://bitcoincore.org/en/download/)):

- the program, here `bitcoin-31.1-x86_64-linux-gnu.tar.gz` (90,293,352 bytes);
- `SHA256SUMS`, a list of 28 file names, each with its SHA-256 hash, a 64-character fingerprint of the file's contents;
- `SHA256SUMS.asc`, signatures over that list. For 31.1 it held **11** signatures.

Since Bitcoin Core 22.0, releases are signed by several builders, whose public keys are kept in the
[guix.sigs repository](https://github.com/bitcoin-core/guix.sigs) under `builder-keys`
([verify-binaries README](https://github.com/bitcoin/bitcoin/blob/master/contrib/verify-binaries/README.md)). Each
builder compiles the release on their own and signs the list only if their result matches.

## How the lab works

[`run.sh`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/verify-a-bitcoin-core-download-yourself/run.sh)
runs in a throwaway Debian container (GnuPG 2.2.40, coreutils 9.1). It downloads the three files from
`bitcoincore.org/bin/bitcoin-core-31.1/`, imports the 41 key files from `guix.sigs` (40 keys), and for each case runs:

- `sha256sum --check` on the program against the checksum list;
- `gpg --verify` on the list, counting good, bad and unknown-key signatures from gpg's machine-readable output.

Nothing is installed or run. I ran it twice, on two separate GitHub-hosted runners (run 47387526635). Both runs gave
the same results for every case.

## The real release

![run.log, case 1: sha256sum says OK, gpg counts 11 good signatures from Ava Chow, Michael Ford, Hennadii Stepanov and 8 more builders](/abhimanyu/articles/verify-a-bitcoin-core-download-yourself/real-release.png)

`sha256sum` said `OK`, and gpg found 11 good signatures. All 11 signing keys were in `guix.sigs/builder-keys`
([`key-check.tsv`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/verify-a-bitcoin-core-download-yourself/evidence/run1/key-check.tsv)).

gpg marks each one `[unknown]`. That only means I haven't told gpg how much I personally trust each key. It isn't a
failure; deciding which keys to trust is the part you do yourself.

## Three fakes

![run.log, cases 2 to 5: one byte changed fails the hash but keeps 11 good signatures; the edited list passes the hash but gets a BAD signature; the fake key is unknown, then Good once imported, and isn't in guix.sigs](/abhimanyu/articles/verify-a-bitcoin-core-download-yourself/fakes-run-log.png)

| Case | What I changed | `sha256sum --check` | `gpg --verify` | Caught by |
| --- | --- | --- | --- | --- |
| 1 | Nothing: the real release | OK | 11 good | (passes everything) |
| 2 | One byte in the program (byte 45,146,676 of 90,293,352) | **FAILED** | 11 good | the hash |
| 3 | Case 2, plus the checksum list edited to the new hash; real signature file | OK | **1 BAD**, 0 good | the signatures |
| 4 | The edited list, signed by a new key "Bitcoin Core (release signing key)" | OK | 1 signature from an **unknown key** | the signatures |
| 5 | Case 4, after importing the fake key (as if the fake site offered it too) | OK | **1 good** | only the key check: the fake fingerprint is in 0 `guix.sigs` files |

**Case 2** is why the hash check matters: the signatures were still all good, because nobody touched the list they sign.

**Case 3** is why the signature check matters: anyone who can swap the download can swap the checksum list next to it,
and then the hash check passes.

**Cases 4 and 5** are why "Good signature" isn't the end. A name on a key is just text anyone can type. gpg said
`Good signature from "Bitcoin Core (release signing key)"`, and it was right: that key really did sign that list. It
just wasn't a key any Bitcoin Core builder uses.

![The summary from run 1: hash and signature results for all five cases, CHECK PASSED](/abhimanyu/articles/verify-a-bitcoin-core-download-yourself/summary.png)

## How to check your own download

1. Download the program, `SHA256SUMS` and `SHA256SUMS.asc` from the same release folder on
   [bitcoincore.org](https://bitcoincore.org/en/download/).
2. **Hash:** check the program's SHA-256 is in `SHA256SUMS` (`sha256sum --ignore-missing --check SHA256SUMS` on Linux,
   `shasum -a 256` on a Mac). You want `OK`.
3. **Signatures:** import the builder keys from [guix.sigs](https://github.com/bitcoin-core/guix.sigs) and run
   `gpg --verify SHA256SUMS.asc SHA256SUMS`. You want several good signatures and no BAD ones.
4. **Who signed:** check the fingerprints of the good signatures are builder keys from `guix.sigs`, not a key that came
   from the same page as the download. The more independent builders you recognise, the better.

## Try it yourself

```bash
git clone https://github.com/Abhimanyu9988/showmerit
cd showmerit/labs/verify-a-bitcoin-core-download-yourself
bash check.sh
```

Needs Docker. It downloads about 90 MB from bitcoincore.org and clones `guix.sigs`, inside a container that's deleted
afterwards. Results land in `evidence/local/`. Set `VERSION=30.2` (or another release) to check a different one.

## What I didn't test

- Windows or macOS downloads: only the Linux x86_64 file. The checksum list and signatures are the same for all.
- Bitcoin Core's own `contrib/verify-binaries/verify.py` script, which automates steps 2 to 4.
- Building the release yourself with Guix and comparing hashes, which is what the builders do.
- An attacker who controls a real builder's key: that's what several independent signatures are for.

## Every file in this lab

- [`check.sh`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/verify-a-bitcoin-core-download-yourself/check.sh)
- [`run.sh`](https://github.com/Abhimanyu9988/showmerit/blob/main/labs/verify-a-bitcoin-core-download-yourself/run.sh)
- [`evidence/`](https://github.com/Abhimanyu9988/showmerit/tree/main/labs/verify-a-bitcoin-core-download-yourself/evidence): both runs (`run.log`, `results.tsv`, `real-signers.tsv`, `key-check.tsv`)

## Sources

- [Bitcoin Core download and verification steps](https://bitcoincore.org/en/download/)
- [Bitcoin Core `contrib/verify-binaries/README.md`](https://github.com/bitcoin/bitcoin/blob/master/contrib/verify-binaries/README.md)
- [bitcoin-core/guix.sigs: builder keys and attestations](https://github.com/bitcoin-core/guix.sigs)

---
_I reproduced this on two GitHub-hosted runners. The lab code and raw output are in the repo. Drafted with AI assistance and reviewed by me._
