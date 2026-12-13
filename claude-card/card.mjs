#!/usr/bin/env node
// ShowMerit Claude card: count your Claude activity on this computer and publish the daily counts as a public gist
// that showmerit.com/claude/ reads. Only dates and counts are shared: never prompts, replies, code or project names.
//
//   node card.mjs              count Claude Code sessions, ask, then publish
//   node card.mjs --export     also add your claude.ai chat history from the official data export (.zip)
//   node card.mjs --hook       used by the Claude Code plugin after each session: update quietly in the background
//                              (after your first --export, it also adds any newer export zip it finds in Downloads)
//
// No dependencies. Publishing goes through the GitHub CLI (gh), so this never sees a token.
import { execFileSync, spawn } from "node:child_process";
import { existsSync, mkdirSync, readFileSync, readdirSync, realpathSync, statSync, writeFileSync } from "node:fs";
import { homedir } from "node:os";
import { basename, join } from "node:path";
import { fileURLToPath } from "node:url";
import { createInterface } from "node:readline/promises";
import { inflateRawSync } from "node:zlib";

const FILE = "showmerit-claude.json";
const SITE = "https://showmerit.com/claude/";
const argv = process.argv.slice(2);
const args = new Set(argv);
const say = (text = "") => process.stdout.write(text + "\n");
const HOME = () => process.env.SHOWMERIT_HOME || join(homedir(), ".showmerit");
const LEDGER = () => join(HOME(), "claude-ledger.json");
const iso = (t) => `${t.getFullYear()}-${String(t.getMonth() + 1).padStart(2, "0")}-${String(t.getDate()).padStart(2, "0")}`;
const dayOf = (stamp) => { const t = new Date(stamp); return Number.isNaN(t.getTime()) ? null : iso(t); };

// ---------- Claude Code transcripts ----------

export function transcriptDirs() {
  const set = process.env.CLAUDE_CONFIG_DIR;
  const roots = set ? set.split(",").map((s) => s.trim()).filter(Boolean) : [join(homedir(), ".config", "claude"), join(homedir(), ".claude")];
  return roots.map((r) => join(r, "projects")).filter((d) => existsSync(d));
}

function walk(dir, depth = 0, out = []) {
  if (depth > 4) return out;
  let entries = [];
  try { entries = readdirSync(dir, { withFileTypes: true }); } catch { return out; }
  for (const e of entries) {
    const p = join(dir, e.name);
    if (e.isDirectory()) walk(p, depth + 1, out);
    else if (e.isFile() && e.name.endsWith(".jsonl")) out.push(p);
  }
  return out;
}

// Tokens per local day in one transcript. Claude Code writes one line per content block, so each reply is counted once.
export function tallyTranscript(text) {
  const days = {}, seen = new Set();
  for (const line of text.split("\n")) {
    if (!line.includes('"usage"')) continue;
    let row;
    try { row = JSON.parse(line); } catch { continue; }
    const u = row && row.message && row.message.usage;
    const date = row && dayOf(row.timestamp);
    if (!u || !date) continue;
    const key = row.message.id && row.requestId ? `${row.message.id}:${row.requestId}` : null;
    if (key) { if (seen.has(key)) continue; seen.add(key); }
    const n = (u.input_tokens || 0) + (u.output_tokens || 0) + (u.cache_creation_input_tokens || 0) + (u.cache_read_input_tokens || 0);
    if (n > 0) days[date] = (days[date] || 0) + Math.round(n);
  }
  return days;
}

// Re-reads only transcripts that changed. Files Claude Code later deletes stay counted in the ledger.
export function scan(ledger) {
  ledger.files = ledger.files || {};
  let changed = 0;
  for (const dir of transcriptDirs()) {
    for (const path of walk(dir)) {
      let st;
      try { st = statSync(path); } catch { continue; }
      if (st.size > 512 * 1024 * 1024) continue;
      const old = ledger.files[path];
      if (old && old.mtimeMs === st.mtimeMs) continue;
      try {
        ledger.files[path] = { mtimeMs: st.mtimeMs, sub: /[\\/]subagents[\\/]/.test(path), days: tallyTranscript(readFileSync(path, "utf8")) };
        changed++;
      } catch { /* unreadable: skip */ }
    }
  }
  return changed;
}

// ---------- claude.ai data export ----------

function unzipEntries(buf, wanted) {
  let eocd = -1;
  for (let i = buf.length - 22; i >= Math.max(0, buf.length - 65557); i--) if (buf.readUInt32LE(i) === 0x06054b50) { eocd = i; break; }
  if (eocd < 0) throw new Error("not a zip file");
  const count = buf.readUInt16LE(eocd + 10);
  let p = buf.readUInt32LE(eocd + 16);
  const out = [];
  for (let n = 0; n < count && buf.readUInt32LE(p) === 0x02014b50; n++) {
    const method = buf.readUInt16LE(p + 10), size = buf.readUInt32LE(p + 20);
    const nameLen = buf.readUInt16LE(p + 28), extraLen = buf.readUInt16LE(p + 30), commentLen = buf.readUInt16LE(p + 32);
    const local = buf.readUInt32LE(p + 42);
    const name = buf.toString("utf8", p + 46, p + 46 + nameLen);
    p += 46 + nameLen + extraLen + commentLen;
    if (!wanted(name)) continue;
    const start = local + 30 + buf.readUInt16LE(local + 26) + buf.readUInt16LE(local + 28);
    const raw = buf.subarray(start, start + size);
    out.push({ name, data: method === 0 ? raw : method === 8 ? inflateRawSync(raw) : null });
  }
  return out.filter((e) => e.data);
}

const isConversations = (name) => /(^|\/)conversations(-\d+)?\.json$/.test(name);

// Messages you sent to Claude per local day. Reads only each message's sender and time.
export function tallyChats(conversations) {
  const days = {};
  for (const c of Array.isArray(conversations) ? conversations : []) {
    for (const m of (c && c.chat_messages) || []) {
      if (!m || m.sender !== "human") continue;
      const date = dayOf(m.created_at);
      if (date) days[date] = (days[date] || 0) + 1;
    }
  }
  return days;
}

export function readExport(path) {
  const buf = readFileSync(path);
  if (path.endsWith(".json")) return tallyChats(JSON.parse(buf.toString("utf8")));
  const files = unzipEntries(buf, isConversations);
  if (!files.length) throw new Error(`${basename(path)} has no conversations.json, so it isn't a Claude data export`);
  const days = {};
  for (const f of files) for (const [d, n] of Object.entries(tallyChats(JSON.parse(f.data.toString("utf8"))))) days[d] = (days[d] || 0) + n;
  return days;
}

// The newest .zip in Downloads that holds conversations.json.
export function findExport(dir = join(homedir(), "Downloads")) {
  let zips = [];
  try { zips = readdirSync(dir).filter((f) => f.toLowerCase().endsWith(".zip")).map((f) => join(dir, f)); } catch { return null; }
  zips.sort((a, b) => statSync(b).mtimeMs - statSync(a).mtimeMs);
  for (const z of zips.slice(0, 30)) {
    try { if (statSync(z).size < 2e9 && unzipEntries(readFileSync(z), isConversations).length) return z; } catch { /* not a readable zip */ }
  }
  return null;
}

// After the first --export, newer export zips in Downloads are added on their own. Only zips newer than the last one
// read are opened, so most runs only list the folder.
export function addExport(ledger, path) {
  const chats = readExport(path);
  ledger.chats = ledger.chats || {};
  for (const [d, n] of Object.entries(chats)) ledger.chats[d] = Math.max(ledger.chats[d] || 0, n);
  ledger.exportAuto = true;
  try { ledger.exportSeen = Math.max(ledger.exportSeen || 0, statSync(path).mtimeMs); } catch { /* keep the old mark */ }
  return chats;
}

export function newerExport(ledger, dir = join(homedir(), "Downloads")) {
  if (!ledger.exportAuto) return null;
  let zips = [];
  try { zips = readdirSync(dir).filter((f) => f.toLowerCase().endsWith(".zip")).map((f) => join(dir, f)); } catch { return null; }
  const fresh = zips.map((z) => { try { return { z, t: statSync(z).mtimeMs, size: statSync(z).size }; } catch { return null; } })
    .filter((x) => x && x.t > (ledger.exportSeen || 0) && x.size < 2e9).sort((a, b) => b.t - a.t);
  for (const { z } of fresh.slice(0, 10)) {
    try { if (unzipEntries(readFileSync(z), isConversations).length) return z; } catch { /* not a readable zip */ }
  }
  return null;
}

// ---------- the card ----------

export function buildCard(ledger, today = new Date()) {
  const map = new Map();
  const get = (date) => { if (!map.has(date)) map.set(date, { date, tokens: 0, sessions: 0, chats: 0 }); return map.get(date); };
  for (const f of Object.values(ledger.files || {})) {
    for (const [date, n] of Object.entries(f.days || {})) { const d = get(date); d.tokens += n; if (!f.sub) d.sessions += 1; }
  }
  for (const [date, n] of Object.entries(ledger.chats || {})) get(date).chats += n;
  const days = [...map.values()].filter((d) => /^\d{4}-\d{2}-\d{2}$/.test(d.date) && (d.tokens || d.chats)).sort((a, b) => a.date.localeCompare(b.date));
  const step = (date, n) => { const [y, m, d] = date.split("-").map(Number); return iso(new Date(y, m - 1, d + n)); };
  let longest = 0, run = 0, prev = "";
  for (const { date } of days) { run = prev && step(prev, 1) === date ? run + 1 : 1; longest = Math.max(longest, run); prev = date; }
  const active = new Set(days.map((d) => d.date));
  let current = 0;
  for (let date = active.has(iso(today)) ? iso(today) : step(iso(today), -1); active.has(date); date = step(date, -1)) current++;
  const sum = (k) => days.reduce((s, d) => s + d[k], 0);
  return {
    schema: "showmerit.claude-activity/v2",
    source: "Claude Code session logs and the claude.ai data export, counted on the owner's computer",
    selfReported: true,
    updated: new Date().toISOString(),
    summary: { activeDays: days.length, longestStreak: longest, currentStreak: current, tokens: sum("tokens"),
               sessions: Object.values(ledger.files || {}).filter((f) => !f.sub && Object.keys(f.days || {}).length).length,
               chats: sum("chats"), firstDay: days[0] ? days[0].date : null, lastDay: days.length ? days[days.length - 1].date : null },
    days,
  };
}

export function loadLedger() {
  try { return JSON.parse(readFileSync(LEDGER(), "utf8")); } catch { return { version: 1, files: {}, chats: {} }; }
}

function saveLedger(ledger) {
  mkdirSync(HOME(), { recursive: true });
  writeFileSync(LEDGER(), JSON.stringify(ledger));
}

// ---------- publishing ----------

function gh(cmd, input) {
  return execFileSync("gh", cmd, { encoding: "utf8", input, stdio: [input == null ? "ignore" : "pipe", "pipe", "pipe"], timeout: 30000 });
}

function ghReady() {
  try { gh(["auth", "status"]); return true; } catch { return false; }
}

function publish(card, ledger) {
  const login = gh(["api", "user", "--jq", ".login"]).trim();
  let id = ledger.gistId;
  if (!id) {
    const found = JSON.parse(gh(["api", "gists?per_page=100"])).find((g) => g.files && g.files[FILE]);
    id = found && found.id;
  }
  const body = JSON.stringify({ description: "My Claude activity, for showmerit.com/claude/", public: true,
    files: { [FILE]: { content: JSON.stringify(card, null, 2) + "\n" } } });
  const saved = JSON.parse(id ? gh(["api", "-X", "PATCH", `gists/${id}`, "--input", "-"], body) : gh(["api", "-X", "POST", "gists", "--input", "-"], body));
  ledger.gistId = saved.id;
  ledger.login = login;
  ledger.lastPublish = Date.now();
  return { login, url: saved.html_url };
}

async function confirm(question) {
  if (args.has("--yes") || !process.stdin.isTTY) return true;
  const rl = createInterface({ input: process.stdin, output: process.stdout });
  const answer = (await rl.question(question)).trim().toLowerCase();
  rl.close();
  return answer === "" || answer === "y" || answer === "yes";
}

// ---------- modes ----------

function hook() {
  // Called by the plugin at the end of each Claude Code session. Prints nothing and never blocks Claude Code.
  const ledger = loadLedger();
  scan(ledger);
  saveLedger(ledger);
  if (ledger.lastPublish && Date.now() - ledger.lastPublish < 120000) return;
  const child = spawn(process.execPath, [fileURLToPath(import.meta.url), "--publish-quiet"], { detached: true, stdio: "ignore" });
  child.unref();
}

function publishQuiet() {
  const ledger = loadLedger();
  const fresh = newerExport(ledger);
  if (fresh) { try { addExport(ledger, fresh); saveLedger(ledger); } catch { /* a broken zip never stops the card */ } }
  const card = buildCard(ledger);
  if (!card.summary.activeDays || !ghReady()) return;
  publish(card, ledger);
  saveLedger(ledger);
}

async function main() {
  say("ShowMerit Claude card");
  const ledger = loadLedger();
  say("Counting Claude Code sessions on this computer...");
  scan(ledger);
  if (args.has("--export")) {
    const i = argv.indexOf("--export"), given = argv[i + 1] && !argv[i + 1].startsWith("--") ? argv[i + 1] : null;
    const path = given || findExport();
    if (!path) {
      say("No Claude data export found in Downloads. In claude.ai on the web or Claude Desktop, open Settings > Privacy > Export data,");
      say("download the zip from the email, then run this again with --export.");
    } else {
      say(`Reading ${basename(path)} (dates only, never what was said)...`);
      addExport(ledger, path);
      say("From now on, the plugin adds each newer export in Downloads by itself after your next Claude Code session.");
    }
  } else {
    const fresh = newerExport(ledger);
    if (fresh) { say(`Adding your newer claude.ai export ${basename(fresh)}...`); addExport(ledger, fresh); }
  }
  saveLedger(ledger);
  const card = buildCard(ledger), s = card.summary;
  if (!s.activeDays) { say("No Claude activity found on this computer. Run this where you use Claude Code, or add --export."); process.exit(1); }
  say(`Found ${s.activeDays} active days: ${s.sessions.toLocaleString("en-US")} Claude Code sessions, ${s.tokens.toLocaleString("en-US")} tokens` +
      (s.chats ? `, ${s.chats.toLocaleString("en-US")} messages in claude.ai.` : "."));
  say("Shared: daily counts only. Never your prompts, replies, code or project names.");
  if (args.has("--local") || !ghReady()) {
    const path = join(args.has("--local") ? process.cwd() : HOME(), FILE);
    writeFileSync(path, JSON.stringify(card, null, 2) + "\n");
    say(`Saved ${path}`);
    if (!args.has("--local")) say("To publish it, sign in to the GitHub CLI (gh auth login) and run this again.");
    return;
  }
  if (!(await confirm("Publish these counts to a public gist on your GitHub? [Y/n] "))) { say("Nothing was published."); return; }
  const { login, url } = publish(card, ledger);
  saveLedger(ledger);
  say(`Published: ${url}`);
  say(`Your card: ${SITE}?u=${login}`);
  say("With the ShowMerit plugin installed, it updates by itself after every Claude Code session.");
}

const runDirectly = (() => { try { return realpathSync(process.argv[1]) === realpathSync(fileURLToPath(import.meta.url)); } catch { return false; } })();
if (runDirectly) {
  if (args.has("--hook")) { try { hook(); } catch { /* never get in Claude Code's way */ } }
  else if (args.has("--publish-quiet")) { try { publishQuiet(); } catch { /* quiet by design */ } }
  else main().catch((err) => { say(`Stopped: ${String(err.message).split("\n")[0]}`); process.exit(1); });
}
