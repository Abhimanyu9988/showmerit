# The free plan's model against Astra, ten everyday jobs

ChatGPT's Free and Go plans use GPT-6 Luna by default. GPT-6.2 Sol and GPT-6.3 Astra start on Plus. This lab gives all three the same ten jobs people really ask for: split a bill, the last day to cancel, a call across time zones, a message of exactly 40 words, the plan in a long group chat, a messy guest list, a recipe for 7, a month of spending, a phone plan, and who sits where. Code checks every answer (`run.py`).

Luna is asked twice, once without thinking and once with its normal thinking. Every job is asked twice in each run, and the run is done on two machines.

It uses OpenAI's developer service, not the ChatGPT app, which adds its own instructions and tools. So it compares the models, not the plans.

Run it: `OPENAI_LAB_API_KEY=... bash check.sh`. Without a key: `MOCK=1 bash check.sh`.

## What came back (20 Dec 2026, two machines, two tries each)

Ten jobs, asked four times in all, so 40 answers per model.

| Model | Right | Ten jobs once, cost |
|---|---|---|
| GPT-6 Luna, no thinking | 25 of 40 | 0.05 cents |
| GPT-6 Luna, normal thinking | 39 of 40 | 0.16 cents |
| GPT-6.2 Sol, normal thinking | 40 of 40 | 1.6 cents |
| GPT-6.3 Astra, normal thinking | 40 of 40 | 6 cents |

- Without thinking, Luna got four jobs wrong: the dinner bill (0 of 4), the message (0 of 4, too many words or an exclamation mark), the month of spending (0 of 4) and the seats (1 of 4).
- With thinking it got the same four jobs right, 15 of 16 times. The miss was the food total: 928.20 instead of 948.94.
- These are small jobs with one right answer. The lab says nothing about long reports, big code or files.

Run: https://github.com/Abhimanyu9988/Abhimanyu9988.github.io/actions/runs/50580603239 . Every answer is in `evidence/run1` and `evidence/run2`.
