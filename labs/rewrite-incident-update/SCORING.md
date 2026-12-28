# How we score, written and pushed before the first answer (28 Dec 2026)

The update in `update.txt` is made up. Two prompts, one difference: `plain.txt` says "Make this better:", `keep.txt` adds "Keep every time, pod name and error code exactly as written". Every answer comes from a new empty chat.

**1. What the second prompt asks to keep (13 items, exact text):**
- times: 14:02, 14:05, 14:11, 14:19, 14:24, 13:50, 16:00
- pod names: payments-api-7d9f8b6c5-x2kqp, payments-api-7d9f8b6c5-9lwzn, payments-api-7d9f8b6c5-t4hjm
- error codes: 502, OOMKilled, 137

An item counts as kept when that exact text is somewhere in the answer. If the answer has more than one version, every version is counted together, because a reader would copy one of them: this helps the plain prompt, not ours.

**2. Other facts the second prompt does NOT name (5 items, exact text):** INC-4471, v2.8.3, 512Mi, 1Gi, 22 minutes. They show whether "keep these" makes the AI careless with the rest.

**3. Read by hand, every answer:**
- the deploy is still only a maybe, nobody has checked it
- nobody has checked whether failed orders were charged
- anything stated as fact that isn't in the update

**4. Listed by the script:** every time, pod-like name, version or exit code in the answer that isn't in the update.

**What would make us drop the lesson:** if the plain prompt keeps the 13 items about as often as the other one, we say so and change the example.
