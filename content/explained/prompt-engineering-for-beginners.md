---
title: 'Prompt Engineering for Beginners: 3 Things to Add'
question: How do beginners write a better prompt?
answer: Add three things to it. Say who will read the answer, say what shape you want, and ask what your notes don't answer. We tried this in Claude on one everyday job, and with the third one in, Claude stopped telling customers to try their order again before anyone knew if they'd been charged.
description: 'Say who reads it, say the shape, ask what is missing. One everyday job, four prompts in Claude, and the real answers to compare.'
date: '2026-12-23'
video: UsWV5dGsolY
video_long: true
video_title: 'Prompt Engineering for Beginners: 3 Things to Add'
video_date: '2026-12-23'
sources:
- title: Our test, the prompts and the answers we used
  url: https://github.com/Abhimanyu9988/showmerit/tree/main/labs/prompt-engineering-3-things-to-add
related:
- gpt-6-3-astra-vs-claude-8-devops-tasks
- claude-fable-5-2-vs-opus-sonnet-haiku-8-devops-tasks
---

```
Turn these notes into an update for our support team. They answer customers and they are not engineers. Give me three short lines: what happened, is it fixed, and what to tell a customer who asks. Then list what a customer may ask that these notes don't answer.
```

That's the whole prompt, and your notes go under it. Take names and anything private out of the notes first.

## The notes we used

We made some up. Checkout is failing for one in five orders, the payments service keeps running out of memory, somebody raises the limit and it's fine again, and at the end there's a question nobody has answered: was it the deploy at 13:50? Support needs something from this because customers are already asking them.

"Summarize this" on its own gets you a good summary, if you're an engineer. Claude had the times right and only called the deploy a suspect. It also wrote "payments pod" and "OOMKilled", which is fair enough, since we hadn't told it that support would be reading.

## Say who will read it

With "they answer customers and they are not engineers" in the prompt, the pod turned into "the system that handles payments" and there was a line support could say to somebody. Claude also noticed that our notes never say if people were charged for the orders that failed, which we got in all three runs. It's a long answer, though, and with ten people waiting nobody is going to read all of it.

## Say what shape you want

Three short lines: what happened, is it fixed, what to tell a customer. It's a lot easier to use. But the third line says "It's working again now, so please try your order again", and the warning about the charges is underneath the three lines, not in them. If you copy the three lines and leave the rest, some of those customers could pay twice. The second run was more careful and said to try again if you didn't get an order confirmation, with the same warning under it.

## Ask what your notes don't answer

This is the one that changed what customers get told. Claude makes a list of what they may ask, and whether they were charged came first both times. We only tried it together with the other two, not on its own. It also stopped telling them to try again. The run in our video says "Before you reorder, let me check whether your first order went through", which only works if support has a way to look up an order, and Claude says that too.

So you do have to go and find out about the charges before you send anything.

## What we didn't try

Other models, or anybody's real notes. It was one made-up set, with Claude Opus 5.6 on 22 December 2026, and we ran each prompt two or three times. You'll get different words from ours, so read them before they go to support.

Claude helped with the test and with this page.

Read next: [Astra 6.3 or Claude?](/explained/astra-6-3-vs-claude-which-one-for-what/) and [What is Claude Duet?](/explained/what-is-claude-duet/)
