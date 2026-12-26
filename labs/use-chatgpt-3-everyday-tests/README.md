# Use ChatGPT? 3 everyday tests

The same three everyday jobs, word for word, to OpenAI's, Google's and Anthropic's models. A new empty chat every time, five per job and model, on two machines: 90 chats.

| Job | File | An answer passes when (written before the first run) |
|---|---|---|
| A moved haircut into the calendar | `calendar.txt` | exactly four lines: 8 January, 16:15, 17:00, 12 Mill Street, and nothing from the old appointment |
| A shopping list from two recipes, minus what's at home | `shopping.txt` | exactly these: 100 g flour, 250 ml milk, 80 g butter, 800 g tomatoes, 1 onion, 1 garlic bulb. No eggs |
| The earliest half hour three people share | `meeting.txt` | exactly 15:00 to 15:30 |

`lab.py` works out the right answers itself and marks every reply. If all three do equally well, that is the result.

Limits: the models through their makers' APIs with default settings, not the ChatGPT, Gemini or Claude apps. Three small jobs, in English, one wording each. Everybody in them is made up. Claude helped write this test and is one of the three tested.
