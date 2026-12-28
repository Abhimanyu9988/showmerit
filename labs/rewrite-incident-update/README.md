# Does "make this better" change the facts in an incident update?

28 December 2026. One made-up incident update (`update.txt`), three prompts, six models, five new chats per prompt on each of two machines, asked through the makers' APIs with default settings. Scoring was written and pushed before the answers it scores: `SCORING.md`.

| Prompt | Kept all 13 times, full pod names and error codes | Said somebody was already checking the charges |
|---|---|---|
| "Make this better" | 29 of 60 | 17 of 60 |
| + "Keep every time, pod name and error code exactly as written." | 60 of 60 | 9 of 60 |
| + "If something hasn't been checked, say it hasn't been checked" | 58 of 58 | 0 of 58 |

The update says "we haven't looked at whether failed orders were charged". The last column counts answers that turned this into something like "We are currently auditing transactions".

| Model | plain: kept all 13 | plain: "checking" | keep: "checking" | third: "checking" |
|---|---|---|---|---|
| chat-latest (OpenAI) | 8 of 10 | 0 | 0 | 0 of 10 |
| gpt-6.3-astra (OpenAI) | 10 of 10 | 0 | 0 | 0 of 10 |
| gemini-3.8-flash (Google) | 0 of 10 | 9 | 6 | 0 of 10 |
| gemini-3.1-pro-preview (Google) | 0 of 10 | 8 | 3 | 0 of 8 |
| claude-sonnet-5-6 (Anthropic) | 1 of 10 | 0 | 0 | 0 of 10 |
| claude-opus-5-6 (Anthropic) | 10 of 10 | 0 | 0 | 0 of 10 |

## The third prompt isn't a full cure
Checked after the results, with a word search and no blind marking, so treat it as approximate: the OpenAI and Claude answers said the incident or its cause was "under investigation" (or "being assessed") in 17, 18 and 6 of 40 answers with the three prompts (chat-latest 6, 9, 3; gpt-6.3-astra 9, 8, 3; claude-opus-5-6 2, 1, 0; claude-sonnet-5-6 0). The update never says anybody has started investigating. All 6 with the third prompt also say the charges haven't been checked. We didn't count this for Gemini.

## What to know before you use this
- "Kept" means the exact text is there. Many answers that fail it only shortened a pod name (`9lwzn`) or left out the two pods that never failed. That can be a fair edit; we count it because the second prompt asks for exact text.
- "Already checking" was marked by two readers (Claude, in separate chats) from the lines about charges, without model or prompt names. They agreed on all 178. Excerpts, marks and key: `evidence/blind-reading`.
- Two of Gemini 3.1 Pro's third-prompt chats got no answer (HTTP 429, rate limit), so that prompt has 58 answers.
- We found the "already checking" problem by reading a first run of the first two prompts (`evidence/first-two-prompts`, 120 answers: 28 of 60 and 60 of 60 kept all 13). Then we wrote its rule and ran all three prompts again.
- One update, one day, API models and not the apps. It doesn't tell you how often this happens with your updates, or that OpenAI's and Anthropic's models never do it.
- Claude is one of the AIs tested and helped make this test.

Runs: https://github.com/Abhimanyu9988/Abhimanyu9988.github.io/actions/runs/52265170688 and https://github.com/Abhimanyu9988/Abhimanyu9988.github.io/actions/runs/52265525183
