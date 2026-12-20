# Meta's Muse Glimmer 1.5 (30B) on a 16 GB computer without a graphics card

It runs, and it's slow: an 80-word answer took between 3 min 40 s and 5 min 15 s on four machines. The biggest of the three
files we tried was the fastest, although its makers' guide asks for more than 16 GB.

Tested 19 and 20 December 2026 on free GitHub runners: 4 virtual CPUs, 16 GB of memory, 3 GB of swap, no graphics card.

## Speed, first pair of runs (speed.sh)

The same question to each file, at most 160 tokens, at most 240 seconds.

| File | Size | [The guide](https://unsloth.ai/docs/models/muse-glimmer) says | Machine 1 | Machine 2 |
| --- | --- | --- | --- | --- |
| UD-IQ2_XXS (2-bit) | 10.74 GB | 12 GB or more | 0.60 tokens/s, cut off | 0.63, cut off |
| UD-Q3_K_XL (3-bit) | 14.12 GB | 16 GB or more | 0.71, cut off | 0.80 |
| UD-Q4_K_XL (4-bit) | 15.69 GB | 17 GB or more | 1.58 | 1.48 |

Where an answer was cut off, the speed is llama.cpp's own last line in `server-*.log`.

## Whole answers (check.sh, biggest file first)

Machines 3 and 4 on 19 December, 5 and 6 on 20 December. Seconds until the answer was complete, then tokens per second.

| File | Question | Machine 3 | Machine 4 | Machine 5 | Machine 6 | Checked by code |
| --- | --- | --- | --- | --- | --- | --- |
| UD-Q4_K_XL | a Kubernetes pod in about 80 words | 219.6 s, 2.20 | 271.7 s, 1.74 | 314.7 s, 1.51 | 306.1 s, 1.64 | not checked |
| UD-Q4_K_XL | a cron schedule | 78.2 s, 2.40 | 111.0 s, 1.85 | 153.4 s, 1.44 | 139.2 s, 1.61 | correct, all four |
| UD-Q4_K_XL | a pattern for Kubernetes names | 118.9 s, 2.27 | 149.1 s, 1.89 | 194.0 s, 1.52 | 182.0 s, 1.61 | correct, all four |
| UD-IQ2_XXS | a Kubernetes pod in about 80 words | cut off at 240 s, 0.96 | cut off at 240 s, 0.75 | cut off at 240 s, 0.60 | cut off at 240 s, 0.61 | - |

The finished answers are word for word the same on the two machines of one day, but not from one day to the next. Most of the
wait is the model thinking before it answers, with the reasoning effort already on "low": on machine 5 the 80-word answer
itself began after 254.5 of the 314.7 seconds. Getting the model ready took another 72 to 111 s each time (4-bit file).

The cron and pattern questions are two of the eight from
[our Claude test](https://showmerit.com/abhimanyu/articles/claude-fable-5-2-vs-opus-sonnet-haiku-8-devops-tasks/).

## What this doesn't show

- A real laptop. These are cloud machines with nearly 15 GB free. With a browser open there's less.
- A Mac, a graphics card, or another program than llama.cpp.
- Why the small files are slower. We only measured that they are: the 2-bit file on all six machines, the 3-bit file on two.
  Our 2-bit file here is an IQ file, a kind known to be slow on a plain processor. On 20 December we added a 2-bit K file and
  a 4-bit IQ file: [the 4-bit ones are the fastest there too](../muse-glimmer-1-5-which-file-cpu/).
- That the 4-bit file fits well: on machines 1 and 2 it left 731 and 117 MB free and filled the 3 GB of swap. On
  machines 3 to 6 it left 212 to 306 MB free, with 1.1 to 1.5 GB of swap in use.
- How good the model is. Two short questions say very little.
- Pictures, video or long texts.

## Run it

```bash
bash speed.sh    # three files, about 18 minutes, 40 GB of downloads
bash check.sh    # whole answers, about 18 minutes, 26 GB of downloads
```

Needs Docker, curl, jq and python3. llama.cpp build 13499, image and model revision are fixed in `check.sh`. The model has no
network while it answers. Runs: [speed](https://github.com/Abhimanyu9988/showmerit/actions/runs/50544688592),
[whole answers, 19 December](https://github.com/Abhimanyu9988/showmerit/actions/runs/50546671000),
[whole answers, 20 December](https://github.com/Abhimanyu9988/showmerit/actions/runs/50573308716). The 20 December files in
`evidence/` were copied out of that run's public log.
