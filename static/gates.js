// The Kubernetes 1.38 removed feature gate check. It reads the names from the table on the page and looks for them in
// the pasted text, here in the browser. The text is never sent, saved, logged or shown again: only names and line numbers are.
(root => {
  const MAX = 1000000;
  // Whole words only: InPlacePodVerticalScaling must not match InPlacePodVerticalScalingExclusiveCPUs, which 1.38.0 still knows.
  function findGates(text, names) {
    const wanted = new Set(names), hits = [];
    text.split(/\r\n|\r|\n/).forEach((line, i) => {
      const hash = line.search(/(^|\s)#/), seen = new Set();
      for (const word of line.matchAll(/[\w-]+/g)) {
        if (!wanted.has(word[0]) || seen.has(word[0])) continue;
        seen.add(word[0]);
        hits.push({ name: word[0], line: i + 1, comment: hash >= 0 && word.index > hash });
      }
    });
    return hits;
  }
  if (typeof module === "object" && module.exports) { module.exports = { findGates }; return; }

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
        for (const h of hits) {
          const item = root.document.createElement("li"), link = root.document.createElement("a");
          link.href = "#" + h.name; link.textContent = h.name;
          item.append(link, ` on line ${h.line}${h.comment ? " (in a comment)" : ""}`);
          list.append(item);
        }
        result.replaceChildren(line, list);
        return;
      }
    }
    result.replaceChildren(line);
  });

  // This page loads no outside script, because people paste configs here. One image request counts the visit, the way
  // GoatCounter's own script does: the page's address, its title and the link you came from. Never anything from the box.
  const { location, navigator, document } = root;
  let skip = navigator.webdriver || location.hostname !== "showmerit.com";
  try { skip ||= root.localStorage.getItem("skipgc") === "t"; } catch { /* no storage: count the visit */ }
  if (!skip) {
    const q = new URLSearchParams({ p: location.pathname, t: document.title, r: document.referrer, rnd: Math.random().toString(36).slice(2, 8) });
    new root.Image().src = document.querySelector("main").dataset.count + "?" + q;
  }
})(typeof window === "undefined" ? globalThis : window);
