---
title: 'What Is Rattle? Anthropic''s New Programming Language'
question: What is Rattle?
answer: Rattle is a new programming language from Anthropic, the company that makes Claude. It's close to Rust, but next to the code you can write what the code promises to do, and the compiler (the tool that turns code into a program) checks a proof of it. It came out on 17 December 2026 as a research preview, and Anthropic says not to use it in production.
description: 'Rattle is Anthropic''s Rust-like language that checks proofs about code. In one demo we counted 713 lines of code and 6,405 lines of rules and proofs.'
date: '2026-12-20'
video: 3G0g7GCx7jY
video_title: What is Rattle? Anthropic's New Programming Language
video_date: '2026-12-20'
sources:
- title: Anthropic, Rattle on GitHub
  url: https://github.com/anthropics/rattle
- title: Anthropic, how to build Rattle and what it needs
  url: https://github.com/anthropics/rattle/blob/main/rattle/README.md
- title: Anthropic, Rattle's threat model with the known holes
  url: https://github.com/anthropics/rattle/blob/main/rattle/docs/THREAT_MODEL.md
- title: Anthropic, the small compiler demo we counted
  url: https://github.com/anthropics/rattle/tree/main/rattle/examples/exprc
---

## How much proof does a program need?

Take a calculator sum, `1 2 add 7 mul neg`, with the numbers first and what to do with them after. One plus two, times seven, then flip the sign, so -21. Anthropic has a demo written in Rattle that turns a sum like that into a small Linux program, and the program prints -21.

The demo is 713 lines of code. Around it are 6,405 lines of rules and proofs, so about nine for every line of code. The other two demos we counted need less per line:

| Demo | Lines of code | Lines of rules and proofs | Rules and proofs per line of code |
|---|---|---|---|
| Calculator compiler | 713 | 6,405 | 9 |
| zlib (compresses files and unpacks them) | 6,213 | 16,290 | 2.6 |
| Ray tracer (draws 3D pictures) | 5,325 | 23,500 | 4.4 |

That's our own count of the first release, blank lines and comments left out. Promises written inside the code files went in as code, so the split isn't perfectly clean.

## Why did Anthropic make a programming language, then?

Because of who'll be typing the code. Anthropic built it with a time in mind when AI writes most of it, and somebody still has to check that. With Rattle the person would read the promises and the compiler would check the proofs.

Reading the promises takes some learning, though. They're in a second language, AnTT, and Anthropic lists this as an open question: "How can we make contracts legible to human readers that aren't familiar with AnTT?" (Contracts are the promises.)

## Does a proof mean there are no bugs?

No. The compiler can misread your code. Anthropic writes that the part that reads it "silently miscompiles some programs", so you can end up with a program that does something you didn't write, with no warning and a proof that still passes. They say Rattle has known holes and there may be more.

Beyond memory safety (the program can't touch memory it shouldn't), a proof only covers the promises somebody wrote down. And a proven program can still run out of memory and stop.

## Rattle vs Rust: can it replace Rust?

Not today. The language and standard library are incomplete and there's no package manager. Anthropic also says it isn't maintained and that they don't take contributions. What you can do is start from ordinary Rust code, without any promises, and get a proof that it's memory safe, often without writing the proof yourself. That's a smaller thing to prove than what the demos above prove.

Building programs 10 times faster than in Rust is a goal, and only for debug builds, the quick ones for testing. Anthropic's README has no measurement for it that we could find.

## Can I install Rattle on Windows or a Mac?

No, it only supports x86-64 Linux. There you build the compiler from source, four to six hours on 12 cores with 32 GiB of memory according to Anthropic. We didn't do that. We haven't built or run any of it, only read the documentation and counted.

Something we did run: [GPT-6.3 Astra and four Claude models on the same 8 jobs](/explained/astra-6-3-vs-claude-which-one-for-what/).

Claude helped make this page.
