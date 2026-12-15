#!/usr/bin/env node
// Session diary: one line per Claude Code session, kept in ~/.session-diary/diary.jsonl on your own computer.
// It saves the folder name, the times and how often each tool ran. Never your prompts, replies or code.
//
//   node diary.mjs save     run by the SessionEnd hook, which sends details of the session as JSON on stdin
//   node diary.mjs today    run by the /session-diary:today skill
import { appendFileSync, existsSync, mkdirSync, readFileSync } from "node:fs";
import { homedir } from "node:os";
import { basename, join } from "node:path";

const HOME = process.env.SESSION_DIARY_HOME || join(homedir(), ".session-diary");
const DIARY = join(HOME, "diary.jsonl");

// The transcript has one JSON object per line. We only need the timestamps and the names of the tools.
function readSession(path) {
  const tools = {}, seen = new Set();
  let start = null, end = null;
  for (const line of readFileSync(path, "utf8").split("\n")) {
    let row;
    try { row = JSON.parse(line); } catch { continue; }
    if (row.timestamp) { start ??= row.timestamp; end = row.timestamp; }
    if (!Array.isArray(row.message?.content)) continue;
    for (const part of row.message.content) {
      if (part.type !== "tool_use" || seen.has(part.id)) continue;
      seen.add(part.id);
      tools[part.name] = (tools[part.name] || 0) + 1;
    }
  }
  return { start, end, tools };
}

function save() {
  const hook = JSON.parse(readFileSync(0, "utf8"));
  if (!hook.transcript_path || !existsSync(hook.transcript_path)) return;
  const session = readSession(hook.transcript_path);
  if (!session.start) return;
  mkdirSync(HOME, { recursive: true });
  appendFileSync(DIARY, JSON.stringify({ id: hook.session_id, folder: basename(hook.cwd || ""), ...session }) + "\n");
}

function today() {
  const sessions = new Map();          // a resumed session is saved again, so the newest line for each id wins
  if (existsSync(DIARY)) {
    for (const line of readFileSync(DIARY, "utf8").split("\n").filter(Boolean)) {
      const s = JSON.parse(line);
      sessions.set(s.id, s);
    }
  }
  const day = new Date().toDateString();
  const mine = [...sessions.values()].filter((s) => new Date(s.end).toDateString() === day);
  if (!mine.length) return console.log("No sessions in the diary yet today. Finish one, then ask again.");
  const clock = (t) => new Date(t).toLocaleTimeString([], { hour: "2-digit", minute: "2-digit" });
  for (const s of mine) {
    const tools = Object.entries(s.tools).sort((a, b) => b[1] - a[1]).map(([name, n]) => `${name} ${n}`).join(", ");
    console.log(`${clock(s.start)} to ${clock(s.end)}  ${s.folder}  ${tools || "just talking"}`);
  }
}

const command = process.argv[2];
if (command === "save") save();
else if (command === "today") today();
else console.log("Use: node diary.mjs save | today");
