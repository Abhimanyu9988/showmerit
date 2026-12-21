---
title: 'What Is Gemini Helium? Google''s New AI Model, Tested on a Dinner Bill'
question: What is Gemini Helium?
answer: Gemini Helium is Google's new AI model, announced on 18 December 2026. It is rolling out in the Gemini app, and developers can use it in the Gemini API and Google AI Studio. In our test it split a dinner bill correctly every time, even on its lowest thinking level.
description: 'Gemini Helium is Google''s new AI model, announced on 18 December 2026. We gave it and the model behind free ChatGPT the same 10 everyday jobs, 4 times each.'
date: '2026-12-21'
video: Ni-RFcFitS0
video_title: "Gemini Helium vs ChatGPT's Free Model: Who Splits the Bill?"
video_date: '2026-12-21'
sources:
- title: Google, "Introducing Gemini Helium"
  url: https://blog.google/innovation-and-ai/models-and-research/gemini-models/introducing-gemini-helium/
- title: OpenAI Help Center, "Choosing a model in ChatGPT"
  url: https://help.openai.com/en/articles/20001354-choosing-a-model-in-chatgpt
- title: Our test, every question and answer
  url: https://github.com/Abhimanyu9988/showmerit/tree/main/labs/gemini-helium-vs-chatgpt-free-10-everyday-jobs
- title: Our earlier test of the ChatGPT models, 20 December 2026
  url: https://github.com/Abhimanyu9988/showmerit/tree/main/labs/chatgpt-free-vs-astra-10-everyday-jobs
related: []
---

## Can I use Gemini Helium for free?

Sometimes, and you may not know when. Google says free users get Gemini Helium "via auto model selection", which means the Gemini app, not you, decides when to use it. Google's footnote adds that most prompts will use Flash-Lite for quick answers. Google is rolling Helium out in the Gemini app, the Gemini API, Google AI Studio, Antigravity and Gemini for business.

## What does Gemini Helium cost for developers?

Google lists $1.50 per million input tokens and $7.50 per million output tokens. Google also says that at its default thinking level it needs over 40% fewer output tokens than Gemini Hydrogen for the same score. In our test, at its default it used about 1,400 output tokens per answer, thinking included, against about 230 for GPT-6 Luna with thinking on. At its lowest level it used about 250. All ten jobs once cost 10.9 cents at Helium's default, 2.4 cents at its lowest level and 0.14 cents for Luna with thinking.

## Gemini Helium vs ChatGPT: who got the dinner bill right?

On 21 December 2026 we gave Gemini Helium and GPT-6 Luna, the model ChatGPT's Free and Go plans use by default in Chat, the same 10 everyday jobs. Code checked every answer. Each job was asked twice on two machines, so 4 answers per job.

The dinner bill: four friends share 46.80 euros of food, Ana also had wine for 14.50, Ben a dessert for 7.90, and everyone adds a 12% tip on their own part. Ana's share is 29.34 euros.

| Model and thinking | Ana's share right | All 10 jobs right |
|---|---|---|
| Gemini Helium, lowest level (minimal) | 4 of 4 | 37 of 40 |
| Gemini Helium, default | 4 of 4 | 40 of 40 |
| GPT-6 Luna, thinking off | 0 of 4 | 26 of 40 |
| GPT-6 Luna, default thinking | 4 of 4 | 38 of 40 |

With its thinking off, Luna gave a different amount for Ana each time, between 17.42 and 17.94 euros.

## Does thinking matter more than the model?

In this test, yes. Setting Luna's thinking to its default fixed the bill. Turning Helium down to its lowest level cost it only one kind of job: it added up a month of spending wrong 3 times out of 4.

## What our test doesn't tell you

We used the developer APIs, not the Gemini or ChatGPT apps. The apps pick the model and how long it thinks themselves, so they can answer differently. These are small jobs with one right answer. We didn't test long reports, files or code.

Our test: [every question and answer](https://github.com/Abhimanyu9988/showmerit/tree/main/labs/gemini-helium-vs-chatgpt-free-10-everyday-jobs).

Read next: [What is GPT-6.3 Astra?](/explained/what-is-gpt-6-3-astra/) and [What is AI?](/explained/what-is-ai/)
