// The Kubernetes 1.38 removed feature gate check. It reads the names from the table on the page and looks for them in
// the pasted text, here in the browser. The text is never sent, saved, logged or shown again: only names and line numbers are.
(root => {
  const MAX = 1000000, SHOWN = 200;
  // Whole words only: InPlacePodVerticalScaling must not match InPlacePodVerticalScalingExclusiveCPUs, which 1.38.0 still knows.
  function findGates(text, names) {
    const wanted = new Set(names), hits = [];
    text.split(/\r\n|\r|\n/).forEach((line, i) => {
      const comment = /^\s*#/.test(line), seen = new Set();      // only a line that starts with #: a # can also sit inside a quoted value
      for (const word of line.replace(/\\[nrt]/g, "  ").matchAll(/[\w-]+/g)) {
        if (!wanted.has(word[0]) || seen.has(word[0])) continue;
        seen.add(word[0]);
        hits.push({ name: word[0], line: i + 1, comment });
      }
    });
    return hits;
  }
  // What fits on the page: the first match of every gate always, then the rest in order, and how many other lines have one.
  function pick(hits, max) {
    const first = new Set();
    const firsts = hits.filter(h => !first.has(h.name) && first.add(h.name)), rest = hits.filter(h => !firsts.includes(h));
    const shown = [...firsts, ...rest].slice(0, Math.max(max, firsts.length)).sort((a, b) => a.line - b.line);
    const lines = new Set(shown.map(h => h.line));
    return { shown, more: new Set(hits.map(h => h.line).filter(n => !lines.has(n))).size };
  }
  if (typeof module === "object" && module.exports) { module.exports = { findGates, pick }; return; }

  const box = root.document.getElementById("config"), result = root.document.getElementById("gate-result");
  const rows = [...root.document.querySelectorAll("#gates tbody tr")].map(row => row.id);
  root.document.getElementById("gate-check").addEventListener("click", () => {
    const text = box.value, line = root.document.createElement("p");
    if (!text.trim()) line.textContent = "Nothing to check yet. Paste a config above.";
    else if (text.length > MAX) line.textContent = "That's over a million characters. Paste one file at a time.";
    else {
      const hits = findGates(text, rows), names = new Set(hits.map(h => h.name)).size;
      if (!hits.length) line.textContent = `None of these ${rows.length} names found in this text. That's all this check looks for.`;
      else {
        line.textContent = `Found ${names} of the ${rows.length} removed names:`;
        const list = root.document.createElement("ul");
        const { shown, more: others } = pick(hits, SHOWN);
        for (const h of shown) {
          const item = root.document.createElement("li"), link = root.document.createElement("a");
          link.href = "#" + h.name; link.textContent = h.name;
          item.append(link, ` on line ${h.line}${h.comment ? " (in a comment)" : ""}`);
          list.append(item);
        }
        if (others) {
          const more = root.document.createElement("li");
          more.textContent = `and ${others} more lines`;
          list.append(more);
        }
        result.replaceChildren(line, list);
        return;
      }
    }
    result.replaceChildren(line);
  });

  // This page loads no outside script, because people paste configs here. One image request counts the visit, the way
  // GoatCounter's own script does: the page's address with any campaign tag, its title and the link you came from. Never anything from the box.
  const { location, navigator, document } = root;
  let skip = navigator.webdriver || location.hostname !== "showmerit.com";
  try { skip ||= root.localStorage.getItem("skipgc") === "t"; } catch { /* no storage: count the visit */ }
  const count = () => {
    const q = new URLSearchParams({ p: location.pathname, t: document.title, r: document.referrer, q: location.search, rnd: Math.random().toString(36).slice(2, 8) });
    new root.Image().src = document.querySelector("main").dataset.count + "?" + q;
  };
  if (!skip && document.prerendering) document.addEventListener("prerenderingchange", count, { once: true });
  else if (!skip) count();
})(typeof window === "undefined" ? globalThis : window);
