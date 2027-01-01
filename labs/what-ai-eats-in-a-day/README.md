# What AI "eats" in a day: ten questions, fresh chats and one long chat

Ten everyday questions to GPT-6 Luna, the model behind ChatGPT's free plan, thinking off. First each in a fresh chat, then all ten in one chat. `run.py` counts requests, tokens, time and list-price cost.

It runs on OpenAI's developer service, not in the ChatGPT app. The app adds its own instructions and may handle old messages its own way. Electricity isn't measured.

## What came back (1 January 2027, two machines)

Tokens are the small pieces of text a model reads and writes.

| | Requests | Tokens read | Tokens written |
|---|---|---|---|
| Ten new chats | 10 and 10 | 163 and 163 | 1,670 and 1,645 |
| One long chat | 10 and 10 | 5,446 and 5,430 | 1,243 and 1,278 |

- In the long chat, every new question sends the whole chat along again. Question 10 alone had 1,319 and 1,332 tokens to read, against 16 in a new chat.
- "Why is the sky blue?" in a new chat: 12 tokens in, 99 and 95 out. The first piece came after 1.22 and 1.07 seconds, the whole answer was there after 1.85 and 1.74 seconds. The two answers use different words.
- At $0.10 per million tokens in and $0.50 out (1 January 2027), that answer costs about $0.00005, so one cent pays for about 200.

Run: https://github.com/Abhimanyu9988/Abhimanyu9988.github.io/actions/runs/53201937329 . Every answer, with the time each piece arrived, is in `evidence/run1` and `evidence/run2`.
