# First AI prompt: vague vs clear

One everyday email, moving a meeting with a coworker, asked for in two ways. Same model, a new empty chat every time.

- `vague.txt`: "Write an email to move a meeting."
- `clear.txt`: who it's for, what's happening, the two new times, the tone, the length and the name to sign with.

**The pass rule, written before the first run.** An answer is ready to send when the email has no blank left to fill in (nothing in square brackets), and it offers both new times, Wednesday 14:00 and Thursday 11:00 (2 PM and 11 AM count). We also count the blanks and the words.
The vague prompt can't pass the second half, because we never told it the times. That is the point being shown: it can only use what you type. So the blanks count is the fair number to compare.

Run: `CLAUDE_LAB_API_KEY` isn't used. `OPENAI_LAB_API_KEY` and `GEMINI_LAB_API_KEY` are. `bash check.sh`. Five new chats per prompt and model, on two machines.

Limits: models through their makers' APIs with default settings, not the ChatGPT or Gemini app, one kind of email, English. Sam, Maya and the meeting are made up.

## Result, 26 December 2026, both machines
https://github.com/Abhimanyu9988/Abhimanyu9988.github.io/actions/runs/51925643238 , every answer in `evidence/both-runs.txt`.

| Model | Vague: ready to send | Blanks in each vague answer | Clear: ready to send |
|---|---|---|---|
| gpt-5.5 | 0 of 10 | 4 or 5 | 10 of 10 |
| gemini-3.1-pro-preview | 0 of 10 | 17 to 33 (it gave several templates at once) | 10 of 10 |
