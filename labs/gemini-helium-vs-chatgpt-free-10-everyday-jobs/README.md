# Gemini Helium and ChatGPT's free model, the same ten everyday jobs

Google released Gemini Helium on 18 Dec 2026. This lab gives it the ten everyday jobs of
[`chatgpt-free-vs-astra-10-everyday-jobs`](../chatgpt-free-vs-astra-10-everyday-jobs/): split a bill, the last day to cancel, a call across time zones, a message of exactly 40 words, the plan in a long group chat, a messy guest list, a recipe for 7, a month of spending, a phone plan, and who sits where. Same prompts, same right answers, same checks, all made by code.

Gemini Helium is asked twice: with its lowest thinking level (`minimal`) and with the API's default. GPT-6 Luna, the model ChatGPT's Free and Go plans use, is asked again on the same day: with no thinking (`none`) and with its default. Every job is asked twice in each run, and the run is done on two machines.

It uses the developer services (Gemini API, OpenAI API), not the Gemini or ChatGPT apps, which add their own instructions and pick the model themselves. So it compares the models, not the apps.

Run it: `GEMINI_LAB_API_KEY=... OPENAI_LAB_API_KEY=... bash check.sh`. Without keys: `MOCK=1 bash check.sh`.

## What came back

Not run yet.
