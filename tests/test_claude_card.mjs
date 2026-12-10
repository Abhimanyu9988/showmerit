// Tests for claude-card/card.mjs: streaks, totals and what gets shared. Run: node tests/test_claude_card.mjs
import assert from "node:assert/strict";
import { summarize } from "../claude-card/card.mjs";

const today = new Date(2026, 11, 10);   // 10 Dec 2026, local time
const usage = { daily: [
  { date: "2026-12-01", totalTokens: 100, modelsUsed: ["claude-opus-4-5-20251101"], inputTokens: 1, modelBreakdowns: [{ cost: 1 }] },
  { date: "2026-12-02", totalTokens: 200, modelsUsed: ["claude-sonnet-4-5"] },
  { date: "2026-12-03", totalTokens: 300 },
  { date: "2026-12-09", totalTokens: 50 },
  { date: "2026-12-10", totalTokens: 50 },
  { date: "2026-12-11", totalTokens: 0 },
  { date: "not-a-date", totalTokens: 999 },
] };

const card = summarize(usage, today);
assert.equal(card.summary.activeDays, 5);
assert.equal(card.summary.longestStreak, 3);
assert.equal(card.summary.currentStreak, 2);
assert.equal(card.summary.tokens, 700);
assert.equal(card.summary.firstDay, "2026-12-01");
assert.equal(card.selfReported, true);
assert.deepEqual(card.days[0], { date: "2026-12-01", tokens: 100, models: ["claude-opus-4-5"] });
assert.deepEqual(Object.keys(card.days[0]).sort(), ["date", "models", "tokens"], "only date, tokens and models are shared");
assert.ok(!JSON.stringify(card).includes("cost"), "costs are not shared");

// A streak that ended yesterday still counts as current; one that ended two days ago doesn't.
assert.equal(summarize({ daily: [{ date: "2026-12-09", totalTokens: 1 }] }, today).summary.currentStreak, 1);
assert.equal(summarize({ daily: [{ date: "2026-12-08", totalTokens: 1 }] }, today).summary.currentStreak, 0);
// Streaks run across month ends.
assert.equal(summarize({ daily: [{ date: "2026-11-30", totalTokens: 1 }, { date: "2026-12-01", totalTokens: 1 }] }, today).summary.longestStreak, 2);
// Odd model names are dropped, not shared.
assert.deepEqual(summarize({ daily: [{ date: "2026-12-01", totalTokens: 1, modelsUsed: ["<b>x</b>", "claude-haiku-4-5"] }] }, today).days[0].models, ["claude-haiku-4-5"]);
assert.equal(summarize({}, today).summary.activeDays, 0);

console.log("claude card tests passed");
