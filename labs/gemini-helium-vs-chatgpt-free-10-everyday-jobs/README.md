# Gemini Helium and ChatGPT's free model, the same ten everyday jobs

Google released Gemini Helium on 18 Dec 2026. This lab gives it the ten everyday jobs of
[`chatgpt-free-vs-astra-10-everyday-jobs`](../chatgpt-free-vs-astra-10-everyday-jobs/): split a bill, the last day to cancel, a call across time zones, a message of exactly 40 words, the plan in a long group chat, a messy guest list, a recipe for 7, a month of spending, a phone plan, and who sits where. Same prompts, same right answers, same checks, all made by code.

Gemini Helium is asked twice: with its lowest thinking level (`minimal`) and with the API's default. GPT-6 Luna, the model ChatGPT's Free and Go plans use, is asked again on the same day: with no thinking (`none`) and with its default. Every job is asked twice in each run, and the run is done on two machines.

It uses the developer services (Gemini API, OpenAI API), not the Gemini or ChatGPT apps, which add their own instructions and pick the model themselves. So it compares the models, not the apps.

Run it: `GEMINI_LAB_API_KEY=... OPENAI_LAB_API_KEY=... bash check.sh`. Without keys: `MOCK=1 bash check.sh`.

## What came back (21 Dec 2026, two machines, two tries each)

Ten jobs, asked four times in all, so 40 answers per model and setting.

| Model, thinking | Right | Ten jobs once, cost |
|---|---|---|
| Gemini Helium, `minimal` | 37 of 40 | 2.4 cents |
| Gemini Helium, API default | 40 of 40 | 10.9 cents |
| GPT-6 Luna, `none` | 26 of 40 | 0.05 cents |
| GPT-6 Luna, API default (`medium`) | 38 of 40 | 0.14 cents |

- **The dinner bill:** Gemini Helium got it right 4 of 4 times at both settings. GPT-6 Luna with no thinking got it wrong 4 of 4 times, with a different amount for Ana each time, between 17.42 and 17.94 instead of 29.34 (Ben: 15.23 to 16.74 instead of 21.95). It got it wrong 4 of 4 times on 20 Dec too. With its thinking on, Luna got it right 4 of 4 times.
- Helium with `minimal` thinking missed only the month of spending (the food total), 3 of 4 times. Luna with thinking missed the call time once and the food total once.
- Helium used far more output tokens: about 1,400 per answer at the default and 250 at `minimal`, against 230 for Luna with thinking. So the right answers cost more with Helium.
- Costs are worked out from the tokens each API reported and the prices on each maker's page (Helium $1.50 and $7.50 per 1M tokens, Luna $0.10 and $0.50). Thinking tokens are counted as output.
- These are small jobs with one right answer. The lab says nothing about long reports, code or files, and nothing about which model the Gemini or ChatGPT app picks for you.

Run: https://github.com/Abhimanyu9988/Abhimanyu9988.github.io/actions/runs/50736429908 . Every answer is in `evidence/run1` and `evidence/run2`.
