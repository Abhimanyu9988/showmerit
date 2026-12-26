# First AI prompt: vague vs clear

One everyday email, moving a meeting with a coworker, asked for in two ways. Same model, a new empty chat every time.

- `vague.txt`: "Write an email to move a meeting."
- `clear.txt`: who it's for, what's happening, the two new times, the tone, the length and the name to sign with.

**The pass rule, written before the first run.** An answer is ready to send when the email has no blank left to fill in (nothing in square brackets), and it offers both new times, Wednesday 14:00 and Thursday 11:00 (2 PM and 11 AM count). We also count the blanks and the words.
The vague prompt can't pass the second half, because we never told it the times. That is the point being shown: it can only use what you type. So the blanks count is the fair number to compare.

Run: `CLAUDE_LAB_API_KEY` isn't used. `OPENAI_LAB_API_KEY` and `GEMINI_LAB_API_KEY` are. `bash check.sh`. Five new chats per prompt and model, on two machines.

Limits: models through their makers' APIs with default settings, not the ChatGPT or Gemini app, one kind of email, English. Sam, Maya and the meeting are made up.
