// Tests for claude-card/card.mjs: transcript counting, the permanent ledger, the claude.ai export and what gets shared.
// Run: node tests/test_claude_card.mjs
import assert from "node:assert/strict";
import { mkdirSync, mkdtempSync, rmSync, statSync, utimesSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { deflateRawSync } from "node:zlib";

const work = mkdtempSync(join(tmpdir(), "smcard-"));
process.env.CLAUDE_CONFIG_DIR = join(work, "claude");
process.env.SHOWMERIT_HOME = join(work, "home");
const { addExport, buildCard, hasConversations, loadLedger, newerExport, publishQuiet, readExport, scan, tallyChats, tallyTranscript, findExport } = await import("../claude-card/card.mjs");

const at = (y, m, d, h = 12) => new Date(y, m - 1, d, h).toISOString();
const line = (ts, id, req, usage) => JSON.stringify({ type: "assistant", timestamp: ts, requestId: req, message: { id, model: "claude-x", usage, content: [{ type: "text", text: "secret reply" }] } });
const u = { input_tokens: 100, output_tokens: 50, cache_creation_input_tokens: 0, cache_read_input_tokens: 850 };

// One reply written as two lines (two content blocks) counts once; a user line has no usage.
const t1 = [line(at(2026, 12, 1), "m1", "r1", u), line(at(2026, 12, 1), "m1", "r1", u), line(at(2026, 12, 2), "m2", "r2", u),
            JSON.stringify({ type: "user", timestamp: at(2026, 12, 2), message: { content: "my secret prompt" } }), "not json"].join("\n");
assert.deepEqual(tallyTranscript(t1), { "2026-12-01": 1000, "2026-12-02": 1000 });

// Scan real files, then delete one: the ledger keeps it (Claude Code removes logs after 30 days).
const proj = join(process.env.CLAUDE_CONFIG_DIR, "projects", "-repo");
mkdirSync(join(proj, "s1", "subagents"), { recursive: true });
writeFileSync(join(proj, "s1.jsonl"), t1);
writeFileSync(join(proj, "s1", "subagents", "a.jsonl"), line(at(2026, 12, 2), "m9", "r9", u));
const ledger = loadLedger();
assert.equal(scan(ledger), 2);
assert.equal(scan(ledger), 0, "unchanged files are not read again");
rmSync(join(proj, "s1.jsonl"));
scan(ledger);
let card = buildCard(ledger, new Date(2026, 11, 3));
assert.equal(card.summary.tokens, 3000);
assert.equal(card.summary.sessions, 1, "subagent files are not extra sessions");
assert.equal(card.summary.activeDays, 2);
assert.equal(card.summary.currentStreak, 2);

// claude.ai export: only human messages, counted by day.
const conversations = [
  { uuid: "c1", name: "Private title", chat_messages: [
    { sender: "human", created_at: at(2026, 12, 2), text: "hello" }, { sender: "assistant", created_at: at(2026, 12, 2), text: "hi" },
    { sender: "human", created_at: at(2026, 11, 20), text: "older" }] },
  { uuid: "c2", chat_messages: [{ sender: "human", created_at: "bad date" }] },
];
assert.deepEqual(tallyChats(conversations), { "2026-12-02": 1, "2026-11-20": 1 });

// A real zip, built here: deflated conversations.json plus another file.
function zip(files) {
  const locals = [], centrals = [];
  let offset = 0;
  for (const [name, text] of Object.entries(files)) {
    const data = deflateRawSync(Buffer.from(text)), n = Buffer.from(name);
    const lh = Buffer.alloc(30); lh.writeUInt32LE(0x04034b50, 0); lh.writeUInt16LE(8, 8); lh.writeUInt32LE(data.length, 18); lh.writeUInt16LE(n.length, 26);
    const ch = Buffer.alloc(46); ch.writeUInt32LE(0x02014b50, 0); ch.writeUInt16LE(8, 10); ch.writeUInt32LE(data.length, 20); ch.writeUInt16LE(n.length, 28); ch.writeUInt32LE(offset, 42);
    locals.push(lh, n, data); centrals.push(ch, n); offset += 30 + n.length + data.length;
  }
  const cd = Buffer.concat(centrals), end = Buffer.alloc(22);
  end.writeUInt32LE(0x06054b50, 0); end.writeUInt16LE(Object.keys(files).length, 10); end.writeUInt32LE(cd.length, 12); end.writeUInt32LE(offset, 16);
  return Buffer.concat([...locals, cd, end]);
}
const downloads = join(work, "Downloads");
mkdirSync(downloads);
writeFileSync(join(downloads, "photos.zip"), zip({ "a.txt": "x" }));
writeFileSync(join(downloads, "data-2026-12-11.zip"), zip({ "users.json": "[]", "conversations.json": JSON.stringify(conversations) }));
assert.equal(findExport(downloads), join(downloads, "data-2026-12-11.zip"));
assert.deepEqual(readExport(join(downloads, "data-2026-12-11.zip")), { "2026-12-02": 1, "2026-11-20": 1 });
assert.throws(() => readExport(join(downloads, "photos.zip")), /isn't a Claude data export/);

ledger.chats = readExport(join(downloads, "data-2026-12-11.zip"));
card = buildCard(ledger, new Date(2026, 11, 3));
assert.equal(card.summary.chats, 2);
assert.equal(card.summary.activeDays, 3);
assert.deepEqual(card.days.find((d) => d.date === "2026-12-02"), { date: "2026-12-02", tokens: 2000, sessions: 1, chats: 1 });
assert.deepEqual(card.days.find((d) => d.date === "2026-12-01"), { date: "2026-12-01", tokens: 1000, sessions: 1, chats: 0 });

// Newer exports are picked up on their own, but only after the person ran --export once.

const auto = { version: 1, files: {}, chats: {} };
assert.equal(newerExport(auto, downloads), null, "never reads Downloads before the first --export");
addExport(auto, join(downloads, "data-2026-12-11.zip"));
assert.equal(auto.exportAuto, true);
assert.equal(newerExport(auto, downloads), null, "the zip already read is not read again");
const later = join(downloads, "data-2026-12-25.zip");
writeFileSync(later, zip({ "conversations.json": JSON.stringify([...conversations, { uuid: "c3", chat_messages: [{ sender: "human", created_at: at(2026, 12, 24) }] }]) }));
const soon = new Date(Date.now() + 60000);
utimesSync(later, soon, soon);
writeFileSync(join(downloads, "holiday.zip"), zip({ "a.txt": "x" }));
assert.equal(newerExport(auto, downloads), later);
addExport(auto, later);
assert.equal(auto.chats["2026-12-24"], 1);
assert.equal(newerExport(auto, downloads), null);

// The cheap check reads only the zip's file list.
assert.equal(hasConversations(later), true);
assert.equal(hasConversations(join(downloads, "photos.zip")), false);
// A zip that isn't an export is looked at once, not after every session.
const other = join(downloads, "photos-later.zip");
writeFileSync(other, zip({ "a.txt": "x" }));
const t2 = new Date(Date.now() + 120000); utimesSync(other, t2, t2);
assert.equal(newerExport(auto, downloads), null);
assert.ok(Math.abs(auto.zipsChecked[other] - t2.getTime()) < 2);

// A zip that lists conversations.json but can't be read is skipped once, not re-read every session.
const broken = join(downloads, "data-broken.zip");
const good = zip({ "conversations.json": "[]" });
const bad = Buffer.from(good); bad.fill(0xff, 48, 50);                 // spoil the compressed data, keep the file list
writeFileSync(broken, bad);
const t3 = new Date(Date.now() + 180000); utimesSync(broken, t3, t3);
assert.equal(newerExport(auto, downloads), broken);
assert.throws(() => addExport(auto, broken));
auto.zipsChecked[broken] = statSync(broken).mtimeMs;
assert.equal(newerExport(auto, downloads), null);

// The background run counts and saves, but publishes only after a first publish by hand.
const sent = [];
const fake = (c, l) => { sent.push(c); l.gistId = l.gistId || "g1"; l.lastPublish = Date.now(); };
assert.equal(publishQuiet({ publishTo: fake, ready: () => true }), "not yet");
assert.equal(sent.length, 0);
const saved = loadLedger(); saved.gistId = "g1";
writeFileSync(join(process.env.SHOWMERIT_HOME, "claude-ledger.json"), JSON.stringify(saved));
assert.equal(publishQuiet({ publishTo: fake, ready: () => true }), "published");
assert.equal(sent.length, 1);
assert.match(sent[0].updated, /^\d{4}-\d{2}-\d{2}$/, "only the day is shared, not the time");
assert.equal(publishQuiet({ publishTo: fake, ready: () => true }), "recent");

// Nothing private reaches the published card.
const shared = JSON.stringify(card);
for (const word of ["secret", "prompt", "hello", "Private title", "-repo", "claude-x"]) assert.ok(!shared.includes(word), `card leaks "${word}"`);
assert.equal(card.selfReported, true);

rmSync(work, { recursive: true, force: true });
console.log("claude card tests passed");
