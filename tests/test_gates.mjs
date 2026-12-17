// Run: node tests/test_gates.mjs. The removed feature gate check finds whole names only, and says where.
import assert from "node:assert";
import { readFileSync } from "node:fs";
import vm from "node:vm";

const code = readFileSync(new URL("../static/gates.js", import.meta.url), "utf8");
const box = { module: { exports: {} } };
vm.runInNewContext(code, box);
const find = (text, names) => JSON.parse(JSON.stringify(box.module.exports.findGates(text, names)));
const lab = new URL("../labs/kubernetes-1-38-upgrade-checks-rc-1-vs-1-37/evidence/v1.38.0/run1/", import.meta.url);
const names = readFileSync(new URL("gates-removed-apiserver.txt", lab), "utf8").split(/\s+/).filter(Boolean);
const known = readFileSync(new URL("new-apiserver-gates.tsv", lab), "utf8").split("\n").map(l => l.split("\t")[0]).filter(Boolean);

assert.equal(names.length, 31);
assert.equal(new Set(find(names.join("\n"), names).map(h => h.name)).size, 31);
assert.deepEqual(find(known.map(n => `  ${n}: true`).join("\n"), names), [], "a gate 1.38.0 still knows was reported");
assert.deepEqual(find(readFileSync(new URL("kind-gate-g138.yaml", lab), "utf8"), names), [{ name: "AggregatedDiscoveryRemoveBetaType", line: 4, comment: false }]);
assert.deepEqual(find(readFileSync(new URL("kind-default.yaml", lab), "utf8"), names), []);
assert.deepEqual(find("a\r\n- --feature-gates=NodeSwap=true,WinDSR=false\r\n", names),
  [{ name: "NodeSwap", line: 2, comment: false }, { name: "WinDSR", line: 2, comment: false }]);
assert.deepEqual(find('{"featureGates": {"NodeSwap": false}}', names), [{ name: "NodeSwap", line: 1, comment: false }]);
assert.deepEqual(find("ServiceAccountTokenNodeBindingValidation: true", names).map(h => h.name), ["ServiceAccountTokenNodeBindingValidation"]);
assert.deepEqual(find("x: 1 # NodeSwap: true\nNodeSwap: true # why", names), [{ name: "NodeSwap", line: 1, comment: false }, { name: "NodeSwap", line: 2, comment: false }]);
assert.deepEqual(find("  # NodeSwap: true", names), [{ name: "NodeSwap", line: 1, comment: true }]);
assert.deepEqual(find('{"note":"see ticket #12","featureGates":{"NodeSwap":true}}', names), [{ name: "NodeSwap", line: 1, comment: false }]);
assert.deepEqual(find('"featureGates:\\n\\tNodeSwap: true\\nWinDSR: true"', names).map(h => h.name), ["NodeSwap", "WinDSR"]);
assert.deepEqual(find("nodeswap: true\nMyNodeSwap: true", names), []);
const many = find("NodeSwap: true\n".repeat(200) + "WinDSR: true", names), few = box.module.exports.pick(many, 200);
assert.equal(few.shown.length, 200);
assert.equal(few.shown.at(-1).name, "WinDSR", "a gate that was found isn't shown");
assert.equal(few.more, 1);
assert.equal(box.module.exports.pick(find("NodeSwap: true, WinDSR: true", names), 200).more, 0);
console.log("ok");
