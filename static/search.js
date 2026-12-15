// Search on the main page: the list of guides is read once, on the first key, and filtered in the browser.
(() => {
  const box = document.getElementById("q"), found = document.getElementById("found");
  let guides;
  const show = async () => {
    const words = box.value.toLowerCase().split(/\s+/).filter(Boolean);
    if (!words.length) return found.replaceChildren();
    guides ??= fetch("/search.json").then(r => r.json());
    const all = await guides;
    if (words.join() !== box.value.toLowerCase().split(/\s+/).filter(Boolean).join()) return;
    const hits = all.map(g => ({ g, inTitle: words.every(w => g.t.toLowerCase().includes(w)) }))
      .filter(({ g, inTitle }) => inTitle || words.every(w => (g.t + " " + g.w).toLowerCase().includes(w)))
      .sort((a, b) => b.inTitle - a.inTitle).slice(0, 6);
    found.replaceChildren(...(hits.length ? hits : [null]).map(hit => {
      const li = document.createElement("li");
      if (!hit) { li.textContent = "No guide on that yet. "; const a = document.createElement("a"); a.href = "/join/"; a.textContent = "Ask us to test it"; li.append(a); return li; }
      const a = document.createElement("a"), day = document.createElement("small");
      a.href = hit.g.u; a.textContent = hit.g.t; day.textContent = hit.g.d; li.append(a, day); return li;
    }));
  };
  box.addEventListener("input", show);
  box.form.addEventListener("submit", event => { const first = found.querySelector("a"); if (first) { event.preventDefault(); location.href = first.href; } });
})();
