# Meta's Muse Glimmer 1.5 (30B) on a 16 GB computer without a graphics card

It runs, and it's slow: an 80-word answer took 3 min 40 s and 4 min 32 s. The biggest of the three files we tried was the
fastest, although its makers' guide asks for more than 16 GB.

Tested 19 December 2026 on free GitHub runners: 4 virtual CPUs, 16 GB of memory, 3 GB of swap, no graphics card.

## Speed, first pair of runs (speed.sh)

The same question to each file, at most 160 tokens, at most 240 seconds.

| File | Size | [The guide](https://unsloth.ai/docs/models/muse-glimmer) says | Machine 1 | Machine 2 |
| --- | --- | --- | --- | --- |
| UD-IQ2_XXS (2-bit) | 10.74 GB | 12 GB or more | 0.60 tokens/s, cut off | 0.63, cut off |
| UD-Q3_K_XL (3-bit) | 14.12 GB | 16 GB or more | 0.71, cut off | 0.80 |
| UD-Q4_K_XL (4-bit) | 15.69 GB | 17 GB or more | 1.58 | 1.48 |

Where an answer was cut off, the speed is llama.cpp's own last line in `server-*.log`.

## Whole answers, second pair of runs (check.sh, biggest file first)

| File | Question | Machine 3 | Machine 4 | Checked by code |
| --- | --- | --- | --- | --- |
| UD-Q4_K_XL | a Kubernetes pod in about 80 words | 219.6 s, 2.20 tokens/s | 271.7 s, 1.74 | not checked |
| UD-Q4_K_XL | a cron schedule | 78.2 s, 2.40 | 111.0 s, 1.85 | correct, both |
| UD-Q4_K_XL | a pattern for Kubernetes names | 118.9 s, 2.27 | 149.1 s, 1.89 | correct, both |
| UD-IQ2_XXS | a Kubernetes pod in about 80 words | no answer after 240 s, 0.96 | no answer after 240 s, 0.75 | - |

The finished answers are word for word the same on both machines. Most of the wait is the model thinking before it answers,
with the reasoning effort already on "low". Getting the model ready took another 72 to 111 s each time (4-bit file).

The cron and pattern questions are two of the eight from
[our Claude test](https://showmerit.com/abhimanyu/articles/claude-fable-5-2-vs-opus-sonnet-haiku-8-devops-tasks/).

## What this doesn't show

- A real laptop. These are cloud machines with nearly 15 GB free. With a browser open there's less.
- A Mac, a graphics card, or another program than llama.cpp.
- Why the small files are slower. We only measured that they are, on four machines.
- That the 4-bit file fits well: it left 117 and 731 MB free and filled the 3 GB of swap.
- How good the model is. Two short questions say very little.
- Pictures, video or long texts.

## Run it

```bash
bash speed.sh    # three files, about 18 minutes, 40 GB of downloads
bash check.sh    # whole answers, about 18 minutes, 26 GB of downloads
```

Needs Docker, curl, jq and python3. llama.cpp build 13499, image and model revision are fixed in `check.sh`. The model has no
network while it answers. Runs: [speed](https://github.com/Abhimanyu9988/showmerit/actions/runs/50544688592),
[whole answers](https://github.com/Abhimanyu9988/showmerit/actions/runs/50546671000).
