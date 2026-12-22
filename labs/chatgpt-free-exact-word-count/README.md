# "Exactly 40 words": ChatGPT's free model with thinking off and on

ChatGPT's Free and Go plans use GPT-6 Luna. We asked it for five everyday texts of an exact length, with thinking off and with its normal thinking. GPT-6.3 Astra, which isn't on the free plan, got the same requests. Code counts the words (`run.py`).

It ran on OpenAI's developer service, not in the ChatGPT app, because there thinking can be switched off for sure. The app adds its own instructions, so your result can differ. OpenAI doesn't say which thinking level the app's Think button uses.

## What came back (22 December 2026, two machines)

| Text, words asked for | Thinking off | Thinking on | Astra |
|---|---|---|---|
| Birthday message, 40 | 0 of 16 | 16 of 16 | 4 of 4 |
| Thank-you note, 30 | 4 of 16 | 16 of 16 | 4 of 4 |
| Out-of-office reply, 25 | 12 of 16 | 16 of 16 | 4 of 4 |
| Dinner invitation, 50 | 1 of 16 | 9 of 16 | 4 of 4 |
| Photo caption, 20 | 0 of 16 | 16 of 16 | 4 of 4 |
| **All five** | **17 of 80** | **73 of 80** | **20 of 20** |

- With thinking off, the 40-word birthday message had 42 to 44 words every time.
- Thinking on isn't perfect: 7 of the 16 invitations had 49 or 52 words.
- A word is what stands between two spaces, so "well-deserved" is one word. Count it as two and the scores are 20, 63 and 20.
- An answer took about 1.3 seconds with thinking off and about 2.4 with it on.

Run: https://github.com/Abhimanyu9988/Abhimanyu9988.github.io/actions/runs/51064912369 . Every answer is in `evidence/run1` and `evidence/run2`.

In ChatGPT's free plan: on the web, choose Think in the message box; on the phone, tap + and then Think harder ([OpenAI's help page](https://help.openai.com/en/articles/20001354-choosing-a-model-in-chatgpt), read 22 December 2026).
