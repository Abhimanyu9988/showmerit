#!/usr/bin/env node
// ShowMerit Claude card: publish your daily Claude Code activity as a public gist that showmerit.com/claude/ reads.
// Shares daily token totals and model names only. No prompts, code, file names or project names leave your machine.
import { execFileSync } from "node:child_process";
import { mkdtempSync, readFileSync, realpathSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { createInterface } from "node:readline/promises";

const FILE = "showmerit-claude.json";
const SITE = "https://showmerit.com/claude/";
const args = new Set(process.argv.slice(2));
const say = (text = "") => process.stdout.write(text + "\n");
const npx = process.platform === "win32" ? "npx.cmd" : "npx";

function readUsage() {
  if (process.env.SHOWMERIT_CCUSAGE_FILE) return JSON.parse(readFileSync(process.env.SHOWMERIT_CCUSAGE_FILE, "utf8"));   // tests
  const raw = execFileSync(npx, ["-y", "ccusage@20", "claude", "daily", "--json", "--offline"],
    { encoding: "utf8", stdio: ["ignore", "pipe", "inherit"], maxBuffer: 64 * 1024 * 1024, shell: process.platform === "win32" });
  return JSON.parse(raw);
}

export function summarize(usage, today = new Date()) {
  const byDate = new Map();
  for (const d of usage.daily || []) {
    const date = String(d.date || "").slice(0, 10);
    const tokens = Math.round(Number(d.totalTokens) || 0);
    if (!/^\d{4}-\d{2}-\d{2}$/.test(date) || tokens <= 0) continue;
    const prev = byDate.get(date) || { date, tokens: 0, models: [] };
    prev.tokens += tokens;
    const models = (d.modelsUsed || []).map((m) => String(m).replace(/-\d{8}$/, "")).filter((m) => /^[\w.-]{1,60}$/.test(m));
    prev.models = [...new Set([...prev.models, ...models])];
    byDate.set(date, prev);
  }
  const days = [...byDate.values()].sort((a, b) => a.date.localeCompare(b.date));
  const iso = (t) => `${t.getFullYear()}-${String(t.getMonth() + 1).padStart(2, "0")}-${String(t.getDate()).padStart(2, "0")}`;
  const step = (date, n) => { const [y, m, d] = date.split("-").map(Number); return iso(new Date(y, m - 1, d + n)); };
  let longest = 0, run = 0, prev = "";
  for (const { date } of days) { run = prev && step(prev, 1) === date ? run + 1 : 1; longest = Math.max(longest, run); prev = date; }
  const active = new Set(days.map((d) => d.date));
  let current = 0;
  for (let date = active.has(iso(today)) ? iso(today) : step(iso(today), -1); active.has(date); date = step(date, -1)) current++;
  return {
    schema: "showmerit.claude-activity/v1",
    source: "Claude Code local logs, read by ccusage",
    selfReported: true,
    updated: new Date().toISOString(),
    summary: {
      activeDays: days.length,
      longestStreak: longest,
      currentStreak: current,
      tokens: days.reduce((sum, d) => sum + d.tokens, 0),
      firstDay: days[0]?.date || null,
      lastDay: days.at(-1)?.date || null,
    },
    days,
  };
}

function gh(argv, input) {
  return execFileSync("gh", argv, { encoding: "utf8", input, stdio: [input == null ? "ignore" : "pipe", "pipe", "pipe"] });
}

function ghReady() {
  try { gh(["auth", "status"]); return true; } catch { return false; }
}

async function confirm(question) {
  if (args.has("--yes") || !process.stdin.isTTY) return true;
  const rl = createInterface({ input: process.stdin, output: process.stdout });
  const answer = (await rl.question(question)).trim().toLowerCase();
  rl.close();
  return answer === "" || answer === "y" || answer === "yes";
}

function publish(card) {
  const login = gh(["api", "user", "--jq", ".login"]).trim();
  const gists = JSON.parse(gh(["api", "gists?per_page=100"]));
  const found = gists.find((g) => g.files && g.files[FILE]);
  const body = JSON.stringify({ description: "My Claude Code activity, for showmerit.com/claude/", public: true,
    files: { [FILE]: { content: JSON.stringify(card, null, 2) + "\n" } } });
  const saved = JSON.parse(found ? gh(["api", "-X", "PATCH", `gists/${found.id}`, "--input", "-"], body)
                                 : gh(["api", "-X", "POST", "gists", "--input", "-"], body));
  return { login, id: saved.id, url: saved.html_url };
}

async function main() {
  say("ShowMerit Claude card");
  say("Reading your Claude Code logs on this computer...");
  const card = summarize(readUsage());
  const s = card.summary;
  if (!s.activeDays) {
    say("No Claude Code activity found on this computer. Run this where you use Claude Code.");
    process.exit(1);
  }
  say(`Found ${s.activeDays} active days, longest streak ${s.longestStreak} days, ${s.tokens.toLocaleString("en-US")} tokens.`);
  say("Shared: daily token totals and model names only. No prompts, code or project names.");

  if (args.has("--local") || !ghReady()) {
    const path = join(args.has("--local") ? process.cwd() : mkdtempSync(join(tmpdir(), "showmerit-")), FILE);
    writeFileSync(path, JSON.stringify(card, null, 2) + "\n");
    say(`Saved ${path}`);
    if (!args.has("--local")) {
      say("To publish it, either sign in to the GitHub CLI (gh auth login) and run this again,");
      say(`or create a public gist at https://gist.github.com named ${FILE} with that file's contents.`);
    }
    return;
  }
  if (!(await confirm("Publish this to a public gist on your GitHub? [Y/n] "))) { say("Nothing was published."); return; }
  const { login, url } = publish(card);
  say(`Published: ${url}`);
  say(`Your card: ${SITE}?u=${login}`);
  say("Run this again any time to update it.");
}

const runDirectly = (() => { try { return realpathSync(process.argv[1]) === realpathSync(fileURLToPath(import.meta.url)); } catch { return false; } })();
if (runDirectly) {
  main().catch((err) => { say(`Stopped: ${err.message.split("\n")[0]}`); process.exit(1); });
}
