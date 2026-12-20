# Muse Glimmer 1.5 (30B) on 16 GB without a graphics card: which file is the fastest?

The 4-bit ones. The 2-bit and 3-bit files are smaller downloads, and on all four machines they were slower, whichever kind
of file we took (K or IQ). `UD-Q4_K_XL` wrote 1.5 to 2.9 times as many tokens a second as any 2-bit or 3-bit file on the
same machine.

Tested 20 December 2026 on free GitHub runners: 4 virtual CPUs, 16 GB of memory, 3 GB of swap, no graphics card,
llama.cpp build 13499. Same question each time, 48 tokens of answer. Files from
[unsloth/Muse-Glimmer-1.5-30B-GGUF](https://huggingface.co/unsloth/Muse-Glimmer-1.5-30B-GGUF).

## Tokens a second while writing the answer

| File | Kind | Size | Machine A | Machine B | Machine C | Machine D |
| --- | --- | --- | --- | --- | --- | --- |
| UD-Q4_K_XL | 4-bit, K | 15.69 GB | 1.66 | 1.08 | 2.29 | 1.50 |
| UD-IQ4_XS | 4-bit, IQ | 15.68 GB | 1.26 | 1.09 | not run | not run |
| UD-Q3_K_XL | 3-bit, K | 14.12 GB | 0.75 | 0.71 | not run | not run |
| UD-Q2_K_XL | 2-bit, K | 12.44 GB | 0.58 | no time left | 0.89 | 0.72 |
| UD-IQ2_XXS | 2-bit, IQ | 10.74 GB | 0.60 | 0.62 | 0.97 | 0.74 |

A: AMD EPYC 7763. B: Intel Xeon Platinum 8573C. C: AMD EPYC 9V45. D: AMD EPYC 9V74. The order of the files was turned
around on B and D, so it can't explain the result.

Reading the question is another matter: there the 2-bit and 3-bit files were a little faster than `UD-Q4_K_XL` on every
machine (on C 10.61 and 11.85 against 9.13 tokens a second).

## Memory

| File | Least memory still available | Most swap used |
| --- | --- | --- |
| UD-Q4_K_XL | 710 to 828 MB | 3 GB, all of it |
| UD-IQ4_XS | 3.6 GB | 3 GB, all of it |
| UD-Q3_K_XL | 8.4 to 8.5 GB | 1.6 and 3 GB |
| UD-Q2_K_XL | 12.0 to 12.4 GB | 0 to 100 MB |
| UD-IQ2_XXS | 13.9 to 14.2 GB | none |

"Available" is the kernel's own number, and it counts the part of the file that can be read from disk again.

## Two threads instead of four

The runners' 4 virtual CPUs are 2 cores with 2 threads each. `UD-Q2_K_XL` was a little faster with `-t 2`: 1.02 against 0.89
on C, 0.81 against 0.72 on D. `UD-Q4_K_XL` went both ways: 1.96 against 2.29, then 2.26 against 1.50. One try each, so
take it as something to try on your own computer.

## What this doesn't show

- A computer with more cores. These have two. The small files may catch up where there is more processor; not tested.
- A Mac, a graphics card, a real laptop, or another program than llama.cpp.
- Why the 2-bit and 3-bit files are slower.
- How good the answers are. Nothing was checked here, the answers stop after 48 tokens.
- Small differences. Each number is one measurement, and the same file can be twice as fast on one machine as on another, so
  compare inside one column only.

## Run it

```bash
bash check.sh    # about 20 to 25 minutes, 67 GB of downloads, needs Docker, curl, jq and python3
```

That is the second pair (C and D): model revision ed6648b of 19 December, newest on the day. The first pair (A and B)
used revision 2f2d818; the three files that were in both pairs have the same size in both. To get its list of files:
`THREADS=" " FILES="UD-Q2_K_XL UD-IQ4_XS UD-Q4_K_XL UD-IQ2_XXS UD-Q3_K_XL" bash check.sh`.

Runs: [first pair](https://github.com/Abhimanyu9988/showmerit/actions/runs/50593595967),
[second pair](https://github.com/Abhimanyu9988/showmerit/actions/runs/50595851316). `evidence/` was copied out of their public
logs. Whole answers and how long they take: [the other lab](../muse-glimmer-1-5-16-gb-no-gpu/).
