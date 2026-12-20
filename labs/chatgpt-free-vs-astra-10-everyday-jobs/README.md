# The free plan's model against Astra, ten everyday jobs

ChatGPT's Free and Go plans use GPT-6 Luna by default. GPT-6.2 Sol and GPT-6.3 Astra start on Plus. This lab gives all three the same ten jobs people really ask for: split a bill, the last day to cancel, a call across time zones, a message of exactly 40 words, the plan in a long group chat, a messy guest list, a recipe for 7, a month of spending, a phone plan, and who sits where. Code checks every answer (`run.py`).

Luna is asked twice, once without thinking and once with its normal thinking. Every job is asked twice in each run, and the run is done on two machines.

It uses OpenAI's developer service, not the ChatGPT app, which adds its own instructions and tools. So it compares the models, not the plans.

Run it: `OPENAI_LAB_API_KEY=... bash check.sh`. Without a key: `MOCK=1 bash check.sh`.
