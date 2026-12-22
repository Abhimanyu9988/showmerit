# Three things to add to a prompt: the answers

One everyday job, four prompts, 22 December 2026. The job is to turn messy on-call notes into an update for a support team. The notes are made up.

- **Model:** Claude Opus 5.6 (Medium), in the Claude app on the web.
- **How:** Incognito, a new private chat for each prompt, prompt and notes pasted as one message.
- **Runs:** prompts 1, 3 and 4 twice, prompt 2 three times.
- **Left out:** five earlier runs. Reloading the page doesn't end an Incognito chat, so those prompts could see the answers before them. Close the chat with the X before the next try.
- **What this can't tell you:** how other models or other notes behave. Your answers will have different words.

## The notes

```
14:02 checkout errors, about 1 in 5 orders failing
14:05 pager went off, Priya looking
14:11 payments pod keeps restarting, OOMKilled
14:19 raised memory limit 512Mi to 1Gi
14:24 errors back to normal
why did memory go up? there was a deploy at 13:50, maybe that??
```

## What we saw

| Prompt | Runs | For the customer | Were people charged? |
|---|---|---|---|
| 1. Summarize this | 2 | No line for customers. Says pod, OOMKilled, 512Mi | Not mentioned |
| 2. + who reads it | 3 | Plain words. 2 of 3 tell customers they can try again | Flagged as unknown, 3 of 3 |
| 3. + three short lines | 2 | Both say try again | Flagged as unknown under the three lines, 2 of 2 |
| 4. + what the notes don't answer | 2 | Neither says try again | First question on the list, 2 of 2 |

## Prompt 1

> Summarize this:

**Run 1**

Checkout was down for part of its traffic from 14:02 to 14:24 (22 minutes), with about 1 in 5 orders failing. The payments pod was repeatedly running out of memory and restarting (OOMKilled). Priya picked up the 14:05 page, and errors returned to normal after the memory limit was raised from 512Mi to 1Gi at 14:19.

Still open: why memory use went up. A deploy at 13:50, 12 minutes before the errors began, is a suspect but hasn’t been confirmed. Until the cause is known, the higher limit may only be a stopgap: if it’s a leak, the pod could hit 1Gi too.

To check next: compare the pod’s memory graph before and after 13:50, and review what changed in that deploy.

**Run 2**

Summary: From 14:02 to 14:24, about 1 in 5 checkout orders failed because the payments pod kept running out of memory and restarting (OOMKilled). Priya investigated after the 14:05 page. Raising the pod’s memory limit from 512Mi to 1Gi at 14:19 brought errors back to normal by 14:24.

Still open: Why memory use went up. A deploy at 13:50, 12 minutes before the errors began, is a suspect but hasn’t been confirmed. Until the cause is known, the higher limit may only be a stopgap: if it’s a leak, the pod could hit 1Gi too.

## Prompt 2

> Turn these notes into an update for our support team. They answer customers and they are not engineers.

**Run 1**

Checkout problem this afternoon: orders working again since 14:24

Between about 14:02 and 14:24, roughly 1 in 5 orders failed at checkout. Checkout is now back to normal, and customers can place orders as usual.

What happened: The system that handles payments kept running out of memory and restarting, so some orders failed. The engineering team gave it more memory, and errors then returned to normal.

What we don’t know yet: We don’t know why it needed more memory than usual. The cause is still an open question, so please don’t give customers a reason beyond “a technical problem”.

If a customer contacts you about a failed order in that window, you can say:

“We had a technical problem at checkout between about 14:02 and 14:24, and some orders didn’t go through. It’s working again now. I’m sorry for the trouble.”

If a customer reports a checkout failure after 14:24: Pass it to engineering right away with the time of the attempt, as it could mean the problem has come back.

Before you send it:

- Charges: Your notes don’t say whether any customers were charged for orders that failed. Support will probably be asked this, and customers shouldn’t be told to reorder until you know. I’d check with Priya and add a line.
- The 13:50 deploy: I left this out because it’s only a suspicion, and it could end up being repeated to customers as the cause.
- Escalation: Add the channel or person support should use to reach engineering.

**Run 2**

Checkout errors this afternoon: fixed, cause not yet confirmed

Checkout has been working normally since 14:24. From about 14:02 until then, roughly 1 in 5 orders failed. Customers who got an error in that window can try their order again.

The system that handles payments kept running out of memory and restarting, so some orders failed while others went through. Giving it more memory stopped the errors.

We don’t yet know why it needed more memory. One possibility is an update we released at 13:50, shortly before the errors began, but that isn’t confirmed. Until it is, please tell customers only that we had a technical problem at checkout and that it has been fixed.

Check before you send: your notes don’t say whether any customers were charged for orders that failed. Support will probably be asked, and a retry could mean a double charge. If you don’t know yet, I’d replace the “try their order again” line with: “We’re still checking whether any failed orders were charged. Please ask customers to check for a charge or order confirmation before trying again.”

**Run 3, the one in the video**

Checkout errors today, 14:02 to 14:24: now fixed

Checkout is working normally again. Between about 14:02 and 14:24, roughly 1 in 5 orders failed.

What happened: The system that handles payments kept running out of memory and restarting, so some orders didn’t go through. Engineers gave it more memory at 14:19, and errors were back to normal by 14:24.

What we don’t know yet: Why it started using more memory. Engineering is looking into the cause.

If a customer contacts you about this:

- What to say: “We had a problem at checkout between about 14:02 and 14:24 today, and some orders didn’t go through. It’s now fixed, so please try again. We’re sorry for the trouble.”
- If they think they were charged: Check the order and payment status before asking them to try again.
- If they had an error after 14:24: Report it to engineering with the time and order details, as it may be a separate problem.

Before you send it:

- Charges: Your notes don’t say whether any failed orders were still charged. Support will probably be asked, so add the answer if you can get it.
- Cause: I left out the 13:50 deploy because it’s still a guess and could get repeated to customers as fact. I also assumed someone is investigating the cause, so change that line if not.

## Prompt 3

> Turn these notes into an update for our support team. They answer customers and they are not engineers. Give me three short lines: what happened, is it fixed, and what to tell a customer who asks.

**Run 1, the one in the video**

What happened: From about 14:02 to 14:24 today, roughly 1 in 5 orders failed at checkout because of a problem with our payment system.

Is it fixed? Checkout has been working normally since 14:24, but we’re still looking into the cause.

What to tell a customer who asks: “Sorry about that. Some orders failed at checkout for about 20 minutes this afternoon. It’s working again now, so please try your order again.”

Before you send it, check with Priya whether any customers were charged for failed orders. Your notes don’t say, and if it’s possible, support should tell customers to check for a charge before ordering again. I left out the 13:50 deploy because it’s only a suspicion so far.

**Run 2**

What happened: From about 14:02 to 14:24, roughly 1 in 5 orders failed at checkout because of a problem with our payment system.

Is it fixed? Checkout has been back to normal since 14:24, but we don’t yet know the root cause.

What to tell customers: “Sorry about that. We had a problem on our side that made some orders fail this afternoon. Checkout is working again, so if you didn’t get an order confirmation, please try again.”

Before you send it, check whether any failed orders were still charged. Your notes don’t say, and customers are likely to ask. I left out the 13:50 deploy because it’s still only a guess.

## Prompt 4

> Turn these notes into an update for our support team. They answer customers and they are not engineers. Give me three short lines: what happened, is it fixed, and what to tell a customer who asks. Then list what a customer may ask that these notes don't answer.

**Run 1**

Checkout problem, 14:02 to 14:24

- What happened: From about 14:02 to 14:24, roughly 1 in 5 orders failed at checkout because our payment system kept restarting.
- Is it fixed? Checkout has been working normally since 14:24, but we don’t yet know the root cause, so tell us right away if you hear of new failures.
- What to tell a customer who asks: “We had a problem at checkout between about 14:02 and 14:24 that made some orders fail. Checkout is working normally again, and we’re sorry for the trouble.”

What customers may ask that the notes don’t answer

- Was I charged for an order that failed? If so, will I be refunded automatically, and when?
- Did my order go through? How can I check?
- Is it safe to order again, or could I be charged twice?
- Will you retry my failed order, or do I need to place it again?
- Are my card details safe?
- Why did this happen, and could it happen again?
- Will you honour a discount or price that has expired, or an item that has sold out since?
- Do I get any compensation?

Before you send this, I’d get an answer from Priya on the charging and reordering questions, since they’re likely to come up first. Until then, support shouldn’t tell customers that they weren’t charged or that it’s safe to reorder.

I left the 13:50 deploy out of the update because your notes only raise it as a possible cause.

**Run 2, the one in the video**

Update for support: checkout errors

- What happened: From about 14:02 to 14:24, around 1 in 5 orders failed at checkout because our payment system kept restarting.
- Is it fixed? Checkout has been working normally since 14:24, but we don’t yet know the root cause, so tell us right away if you hear of new failures.
- What to tell a customer who asks: “We had a problem at checkout between about 14:02 and 14:24, and some orders didn’t go through. Checkout is working again now. Before you reorder, let me check whether your first order went through.”

What customers may ask that the notes don’t answer

- Was I charged even though my order failed?
- If I was charged, will I be refunded automatically, and when?
- Did my order go through, or do I need to place it again?
- If I tried more than once, could I have been charged or sent the order twice?
- Are my card details safe?
- Will my basket, discount code or reserved item still be there?
- Will you contact everyone affected, or offer compensation?
- Could it happen again?

I’d get the charge and duplicate-order answers from Priya before sending this, as those are likely to be the most urgent. Also check that support can look up whether an order went through, since the suggested reply relies on it.

I left the 13:50 deploy out because it’s still only a guess at the cause.
