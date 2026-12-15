// Run: node test.mjs
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { mkdtempSync, readFileSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

const dir = mkdtempSync(join(tmpdir(), "diary-"));
const script = new URL("./session-diary/diary.mjs", import.meta.url).pathname;
const run = (command, input) => execFileSync("node", [script, command], { input, encoding: "utf8", env: { ...process.env, SESSION_DIARY_HOME: dir } });

assert.match(run("today"), /No sessions/);

const now = new Date().toISOString();
const tool = (id, name) => ({ type: "assistant", timestamp: now, message: { content: [{ type: "tool_use", id, name, input: {} }] } });
const transcript = join(dir, "transcript.jsonl");
const rows = [{ type: "user", timestamp: now, message: { content: "my secret prompt" } }, tool("1", "Edit"), tool("1", "Edit"), tool("2", "Edit"), tool("3", "Bash")];
writeFileSync(transcript, rows.map((r) => JSON.stringify(r)).join("\n") + "\nnot json\n");
const hook = JSON.stringify({ session_id: "a", transcript_path: transcript, cwd: "/home/me/my-app", reason: "other" });

run("save", hook);
run("save", hook);                                           // the same session, resumed and ended again
const lines = run("today").trim().split("\n");
assert.equal(lines.length, 1, "a resumed session shows once");
assert.match(lines[0], /my-app {2}Edit 2, Bash 1$/);         // a repeated tool id counts once
assert.doesNotMatch(readFileSync(join(dir, "diary.jsonl"), "utf8"), /secret/, "prompts never reach the diary");

run("save", JSON.stringify({ session_id: "b", transcript_path: join(dir, "missing.jsonl") }));   // no transcript: no line, no crash
assert.equal(run("today").trim().split("\n").length, 1);
console.log("All good");
