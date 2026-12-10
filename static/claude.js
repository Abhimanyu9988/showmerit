// Claude card: reads a person's public gist (showmerit-claude.json) and their merged work straight from GitHub,
// in the visitor's browser. ShowMerit stores nothing. Every number is worked out from the days shown on the grid.
(() => {
  const FILE = "showmerit-claude.json";
  const $ = (id) => document.getElementById(id);
  const form = $("cc-form"), input = $("cc-user"), out = $("cc-result");
  const el = (tag, cls, text) => {
    const node = document.createElement(tag);
    if (cls) node.className = cls;
    if (text != null) node.textContent = text;
    return node;
  };
  const say = (text) => out.replaceChildren(el("p", "note", text));
  const iso = (t) => `${t.getFullYear()}-${String(t.getMonth() + 1).padStart(2, "0")}-${String(t.getDate()).padStart(2, "0")}`;
  const fmt = (n) => n >= 1e9 ? (n / 1e9).toFixed(1) + "B" : n >= 1e6 ? (n / 1e6).toFixed(1) + "M" : n >= 1e3 ? Math.round(n / 1e3) + "K" : String(n);
  const api = (path) => fetch("https://api.github.com/" + path, { headers: { Accept: "application/vnd.github+json" } });

  // The last 365 days, oldest first, with each day's tokens (0 if none).
  function year(days) {
    const map = new Map();
    for (const d of Array.isArray(days) ? days : []) {
      const date = String(d && d.date || "").slice(0, 10), tokens = Math.round(Number(d && d.tokens) || 0);
      if (/^\d{4}-\d{2}-\d{2}$/.test(date) && tokens > 0) map.set(date, (map.get(date) || 0) + tokens);
    }
    const now = new Date(), list = [];
    for (let i = 364; i >= 0; i--) {
      const t = new Date(now.getFullYear(), now.getMonth(), now.getDate() - i);
      list.push({ t, date: iso(t), tokens: map.get(iso(t)) || 0 });
    }
    return list;
  }

  function stats(list) {
    let longest = 0, run = 0;
    for (const d of list) { run = d.tokens ? run + 1 : 0; longest = Math.max(longest, run); }
    let current = 0;
    for (let i = list[list.length - 1].tokens ? list.length - 1 : list.length - 2; i >= 0 && list[i].tokens; i--) current++;
    return { active: list.filter((d) => d.tokens).length, longest, current, tokens: list.reduce((s, d) => s + d.tokens, 0) };
  }

  function grid(list) {
    const box = el("div", "cc-heat");
    box.setAttribute("role", "img");
    const top = Math.max(1, ...list.map((d) => d.tokens).filter(Boolean).sort((a, b) => a - b).slice(-Math.max(1, Math.ceil(list.length * 0.05))));
    for (let i = 0; i < list[0].t.getDay(); i++) box.append(el("i", "pad"));
    for (const d of list) {
      const level = !d.tokens ? 0 : d.tokens < top * 0.25 ? 1 : d.tokens < top * 0.5 ? 2 : d.tokens < top * 0.8 ? 3 : 4;
      const cell = el("i", "l" + level);
      cell.title = `${d.date}: ${d.tokens ? fmt(d.tokens) + " tokens" : "no activity"}`;
      box.append(cell);
    }
    box.setAttribute("aria-label", `Daily Claude Code activity from ${list[0].date} to ${list[list.length - 1].date}`);
    const scroll = el("div", "cc-scroll");
    scroll.append(box);
    requestAnimationFrame(() => { scroll.scrollLeft = scroll.scrollWidth; });
    return scroll;
  }

  function fact(n, label) {
    const div = el("div");
    div.append(el("dd", "", n), el("dt", "", label));
    return div;
  }

  function card({ who, avatar, days, proof, merged }) {
    const list = year(days), s = stats(list);
    const wrap = el("div", "cc-card");
    const head = el("div", "cc-who");
    if (avatar) { const img = el("img"); img.src = avatar; img.alt = ""; img.width = 52; img.height = 52; head.append(img); }
    const name = el("div");
    name.append(el("b", "", who), el("small", "", "Claude Code, last 12 months"));
    head.append(name);
    const facts = el("dl", "facts");
    facts.append(fact(String(s.active), "active days"), fact(s.longest + "d", "longest streak"),
                 fact(s.current + "d", "current streak"), fact(fmt(s.tokens), "tokens"));
    if (merged) facts.append(fact(String(merged.count), "merged pull requests"));
    wrap.append(head, facts, grid(list));
    const legend = el("p", "cc-legend note");
    legend.append("Less ");
    for (let i = 0; i < 5; i++) legend.append(el("i", "l" + i));
    legend.append(" More");
    wrap.append(legend);
    const src = el("p", "note");
    if (proof) {
      src.append("Self-reported from Claude Code's local logs. ");
      const a = el("a", "", "See the data");
      a.href = proof;
      src.append(a);
      if (merged) {
        src.append(". Merged pull requests come from GitHub: ");
        const m = el("a", "", "see them");
        m.href = merged.url;
        src.append(m);
      }
      src.append(".");
    } else src.append("Built in your browser from what you pasted. Nothing was saved.");
    wrap.append(src);
    return wrap;
  }

  function share(login, gistId) {
    const page = `https://showmerit.com/claude/?u=${login}`;
    const raw = `https://gist.githubusercontent.com/${login}/${gistId}/raw/${FILE}`;
    const badge = `https://img.shields.io/badge/dynamic/json?url=${encodeURIComponent(raw)}&query=%24.summary.activeDays&label=Claude%20Code%20active%20days&color=1a3fd0`;
    const md = `[![Claude Code active days](${badge})](${page})`;
    const box = el("div", "cc-share");
    box.append(el("h3", "", "Share your card"));
    for (const [label, text] of [["Link", page], ["Badge for your GitHub README", md]]) {
      const row = el("div", "cc-copy");
      const code = el("code", "", text);
      const button = el("button", "button", "Copy");
      button.type = "button";
      button.addEventListener("click", async () => {
        try { await navigator.clipboard.writeText(text); button.textContent = "Copied"; } catch { button.textContent = "Select and copy"; }
        setTimeout(() => { button.textContent = "Copy"; }, 1800);
      });
      row.append(el("small", "", label), code, button);
      box.append(row);
    }
    return box;
  }

  async function merged(login) {
    const since = iso(new Date(Date.now() - 365 * 864e5));
    const q = `author:${login} is:pr is:merged merged:>=${since} -user:${login}`;
    try {
      const r = await api(`search/issues?q=${encodeURIComponent(q)}&per_page=1`);
      if (!r.ok) return null;
      const n = Number((await r.json()).total_count);
      return Number.isFinite(n) ? { count: n, url: `https://github.com/search?type=pullrequests&q=${encodeURIComponent(q)}` } : null;
    } catch { return null; }
  }

  async function lookup(user) {
    if (!/^[a-z\d](?:[a-z\d-]{0,37}[a-z\d])?$/i.test(user)) { say("Enter a GitHub username, such as torvalds."); return; }
    window.goatcounter?.count?.({ path: "claude-card", title: "Claude card looked up", event: true });
    say("Looking for the card on GitHub...");
    try {
      const r = await api(`users/${user}/gists?per_page=100`);
      if (r.status === 404) { say(`There's no GitHub user called ${user}.`); return; }
      if (r.status === 403 || r.status === 429) { say("GitHub needs a short pause. Try again in a minute."); return; }
      const gist = (await r.json()).find((g) => g.files && g.files[FILE]);
      if (!gist) { say(`${user} has no Claude card yet. Steps to make one are below.`); return; }
      const full = await (await api(`gists/${gist.id}`)).json();
      const data = JSON.parse(full.files[FILE].content || "{}");
      const login = full.owner.login;
      out.replaceChildren(card({ who: login, avatar: full.owner.avatar_url, days: data.days, proof: full.html_url, merged: await merged(login) }),
                          share(login, full.id));
      history.replaceState(null, "", `?u=${encodeURIComponent(login)}`);
    } catch { say("Couldn't read that card. If you just published it, wait a minute and try again."); }
  }

  for (const button of document.querySelectorAll("[data-copy]")) {
    button.addEventListener("click", async () => {
      try { await navigator.clipboard.writeText(button.dataset.copy); button.textContent = "Copied"; } catch { button.textContent = "Select and copy"; }
      setTimeout(() => { button.textContent = "Copy"; }, 1800);
    });
  }

  form.addEventListener("submit", (event) => { event.preventDefault(); lookup(input.value.trim().replace(/^@/, "")); });
  const start = new URLSearchParams(location.search).get("u");
  if (start) { input.value = start; lookup(start); }

  $("cc-paste-go").addEventListener("click", () => {
    const note = $("cc-paste-note");
    try {
      const j = JSON.parse($("cc-paste").value);
      const rows = Array.isArray(j) ? j : j.daily || j.days || [];
      const days = rows.map((d) => ({ date: d.date, tokens: d.totalTokens ?? d.tokens }));
      if (!year(days).some((d) => d.tokens)) throw new Error("empty");
      out.replaceChildren(card({ who: "Your card (preview)", days }));
      note.textContent = "";
      out.scrollIntoView({ behavior: "smooth" });
    } catch { note.textContent = "That didn't look like ccusage daily JSON with activity in the last 12 months."; }
  });
})();
