// Claude card, built in the visitor's browser from public GitHub data. ShowMerit stores nothing and needs no login.
// Main source: commits Claude helped write (Claude Code adds a "Co-Authored-By: Claude" line), each one a public proof.
// Optional extra: the person's own gist (showmerit-claude.json) with token totals from their laptop, marked self-reported.
// Every number is worked out from the days drawn on the grid.
(() => {
  const FILE = "showmerit-claude.json";
  const PAGES = 5;                       // up to 500 commits; unauthenticated GitHub search allows 10 calls a minute
  const $ = (id) => document.getElementById(id);
  const form = $("cc-form"), input = $("cc-user"), out = $("cc-result");
  const el = (tag, cls, text) => {
    const node = document.createElement(tag);
    if (cls) node.className = cls;
    if (text != null) node.textContent = text;
    return node;
  };
  const link = (text, href) => { const a = el("a", "", text); a.href = href; return a; };
  const say = (text) => out.replaceChildren(el("p", "note", text));
  const iso = (t) => `${t.getFullYear()}-${String(t.getMonth() + 1).padStart(2, "0")}-${String(t.getDate()).padStart(2, "0")}`;
  const fmt = (n) => n >= 1e9 ? (n / 1e9).toFixed(1) + "B" : n >= 1e6 ? (n / 1e6).toFixed(1) + "M" : n >= 1e3 ? Math.round(n / 1e3) + "K" : String(n);
  let resetAt = 0;                       // when GitHub's limit for this visitor resets, from its own reply
  const api = async (path) => {
    const r = await fetch("https://api.github.com/" + path, { headers: { Accept: "application/vnd.github+json" } });
    if (r.status === 403 || r.status === 429) resetAt = Math.max(resetAt, Number(r.headers.get("x-ratelimit-reset") || 0) * 1000);
    return r;
  };
  const pause = () => {
    const at = resetAt > Date.now() ? new Date(resetAt) : null;
    return at ? `GitHub limits lookups from one connection. Try again after ${String(at.getHours()).padStart(2, "0")}:${String(at.getMinutes()).padStart(2, "0")}.`
              : "GitHub needs a short pause. Try again in a minute.";
  };
  const plural = (n, word) => `${n} ${word}${n === 1 ? "" : "s"}`;
  const since = () => iso(new Date(Date.now() - 364 * 864e5));

  // The last `span` days, oldest first. Each day: Claude commits, plus the laptop's Claude Code tokens and claude.ai messages.
  function year(commits, laptop, span = 365) {
    const c = new Map(), t = new Map(), h = new Map();
    for (const { date } of commits) c.set(date, (c.get(date) || 0) + 1);
    for (const d of Array.isArray(laptop) ? laptop : []) {
      const date = String(d && d.date || "").slice(0, 10), tokens = Math.round(Number(d && (d.tokens ?? d.totalTokens)) || 0);
      const chats = Math.round(Number(d && d.chats) || 0);
      if (!/^\d{4}-\d{2}-\d{2}$/.test(date)) continue;
      if (tokens > 0) t.set(date, (t.get(date) || 0) + tokens);
      if (chats > 0) h.set(date, (h.get(date) || 0) + chats);
    }
    const now = new Date(), list = [];
    for (let i = span - 1; i >= 0; i--) {
      const day = new Date(now.getFullYear(), now.getMonth(), now.getDate() - i), date = iso(day);
      list.push({ day, date, commits: c.get(date) || 0, tokens: t.get(date) || 0, chats: h.get(date) || 0 });
    }
    return list;
  }

  function stats(list) {
    const on = (d) => d.commits || d.tokens || d.chats;
    let longest = 0, run = 0;
    for (const d of list) { run = on(d) ? run + 1 : 0; longest = Math.max(longest, run); }
    let current = 0;
    for (let i = on(list[list.length - 1]) ? list.length - 1 : list.length - 2; i >= 0 && on(list[i]); i--) current++;
    return {
      active: list.filter(on).length, longest, current,
      commits: list.reduce((s, d) => s + d.commits, 0), tokens: list.reduce((s, d) => s + d.tokens, 0), chats: list.reduce((s, d) => s + d.chats, 0),
    };
  }

  function grid(list) {
    const box = el("div", list.length <= 120 ? "cc-heat wide" : "cc-heat");
    box.setAttribute("role", "img");
    box.setAttribute("aria-label", `Daily Claude activity from ${list[0].date} to ${list[list.length - 1].date}`);
    const scoreOf = (d) => d.commits + d.chats + (d.tokens ? 1 : 0);
    const top = Math.max(1, ...list.map(scoreOf).filter(Boolean).sort((a, b) => a - b).slice(-Math.max(1, Math.ceil(list.length * 0.05))));
    for (let i = 0; i < list[0].day.getDay(); i++) box.append(el("i", "pad"));
    for (const d of list) {
      const s = scoreOf(d);
      const cell = el("i", "l" + (!s ? 0 : s < top * 0.25 ? 1 : s < top * 0.5 ? 2 : s < top * 0.8 ? 3 : 4));
      const parts = [d.commits && plural(d.commits, "commit"), d.chats && plural(d.chats, "message"), d.tokens && fmt(d.tokens) + " tokens"].filter(Boolean);
      cell.title = `${d.date}: ${parts.length ? parts.join(", ") : "no activity"}`;
      box.append(cell);
    }
    const scroll = el("div", "cc-scroll");
    scroll.append(box);
    requestAnimationFrame(() => { scroll.scrollLeft = scroll.scrollWidth; });
    return scroll;
  }

  // Awards: milestones reached in the last 12 months. Tiers are fixed thresholds, not a ranking against anyone.
  const TIERS = ["Bronze", "Silver", "Gold"];
  function awards(state) {
    const commits = (state.gh ? state.gh.commits : []).filter((c) => c.date >= since());
    const list = year(commits, state.laptop ? state.laptop.days : [], 365), s = stats(list);
    const login = state.login, from = since();
    const repos = new Set(commits.map((c) => c.repo));
    const others = commits.filter((c) => c.repo.split("/")[0].toLowerCase() !== login.toLowerCase());
    const search = (q) => `https://github.com/search?type=commits&q=${encodeURIComponent(q)}`;
    const mine = `author:${login} "Co-Authored-By: Claude" author-date:>=${from}`;
    const days = state.laptop ? "GitHub and self-reported days" : "GitHub";
    const rows = [
      { n: commits.length, at: [10, 100, 500], what: (t) => `${t}+ commits with Claude`, src: "GitHub", proof: search(mine) },
      { n: repos.size, at: [3, 5, 10], what: (t) => `${t}+ projects built with Claude`, src: "GitHub", proof: search(mine) },
      { n: others.length, at: [1, 10, 50], what: (t) => t === 1 ? "Helped another project with Claude" : `${t}+ commits with Claude to other projects`, src: "GitHub", proof: search(`${mine} -user:${login}`) },
      { n: s.longest, at: [7, 30, 100], what: (t) => `${t}-day streak`, src: days, proof: state.laptop ? state.laptop.url : search(mine) },
      { n: s.active, at: [30, 100, 250], what: (t) => `${t} active days`, src: days, proof: state.laptop ? state.laptop.url : search(mine) },
      { n: s.chats, at: [100, 1000, 10000], what: (t) => `${t.toLocaleString("en-US")}+ messages to Claude`, src: "self-reported", proof: state.laptop && state.laptop.url },
    ];
    const box = el("div", "cc-awards");
    box.append(el("h3", "", "Awards, last 12 months"));
    const earned = el("ul", "cc-medals"), next = [];
    for (const r of rows) {
      let tier = -1;
      r.at.forEach((t, i) => { if (r.n >= t) tier = i; });
      if (tier >= 0) {
        const li = el("li", "m" + tier);
        li.append(el("span", "medal", TIERS[tier]), el("b", "", r.what(r.at[tier])));
        const src = el("small", "", r.src);
        if (r.proof) src.append(" · ", link("proof", r.proof));
        li.append(src);
        earned.append(li);
      }
      if (tier < 2 && r.n > 0) next.push({ text: r.what(r.at[tier + 1]), left: r.at[tier + 1] - r.n, share: r.n / r.at[tier + 1] });
    }
    if (earned.children.length) box.append(earned);
    else box.append(el("p", "note", "No awards yet. The first ones come at 10 commits with Claude, a 7-day streak or 30 active days."));
    next.sort((a, b) => b.share - a.share);
    if (next.length) box.append(el("p", "note", "Next: " + next.slice(0, 2).map((x) => `${x.text} (${x.left.toLocaleString("en-US")} to go)`).join(", ") + "."));
    return box;
  }

  function fact(n, label) {
    const div = el("div");
    div.append(el("dd", "", n), el("dt", "", label));
    return div;
  }

  const SPANS = [[91, "3 months"], [365, "12 months"]];
  const MONTHS = "Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec".split(" ");

  // What Claude helped build in the range: busiest repos and the latest commits, each linked to GitHub.
  function built(commits, login) {
    const box = el("div", "cc-built");
    const byRepo = new Map();
    for (const c of commits) byRepo.set(c.repo, (byRepo.get(c.repo) || 0) + 1);
    const repos = [...byRepo].sort((a, b) => b[1] - a[1]);
    box.append(el("h3", "", "What Claude helped build"));
    const ul = el("ul", "ledger");
    for (const [repo, n] of repos.slice(0, 5)) {
      const li = el("li");
      const [owner, name] = repo.split("/");
      const claim = el("div", "claim", name);
      if (owner.toLowerCase() !== login.toLowerCase()) claim.append(el("small", "", repo));
      const q = `repo:${repo} author:${login} "Co-Authored-By: Claude"`;
      const stub = link("", `https://github.com/search?type=commits&q=${encodeURIComponent(q)}`);
      stub.className = "stub";
      stub.append(el("span", "", plural(n, "commit")));
      li.append(claim, stub);
      ul.append(li);
    }
    box.append(ul);
    if (repos.length > 5) box.append(el("p", "note", `And ${plural(repos.length - 5, "more repo")}.`));
    box.append(el("h3", "", "Latest"));
    const latest = el("ul", "ledger");
    for (const c of commits.slice(0, 3)) {
      const li = el("li");
      const claim = el("div", "claim", c.title);
      claim.append(el("small", "", c.repo.split("/")[0].toLowerCase() === login.toLowerCase() ? c.repo.split("/")[1] : c.repo));
      const stub = link("", c.url);
      stub.className = "stub";
      stub.append(el("span", "", MONTHS[Number(c.date.slice(5, 7)) - 1] + " " + Number(c.date.slice(8, 10))));
      li.append(claim, stub);
      latest.append(li);
    }
    box.append(latest);
    return box;
  }

  function card(state) {
    const { who, avatar, gh, laptop, merged, span, login } = state;
    const first = year([], [], span)[0].date;
    const commits = gh ? gh.commits.filter((c) => c.date >= first) : [];
    const list = year(commits, laptop ? laptop.days : [], span), s = stats(list);
    const label = SPANS.find((x) => x[0] === span)[1];
    const wrap = el("div", "cc-card");
    const head = el("div", "cc-who");
    if (avatar) { const img = el("img"); img.src = avatar; img.alt = ""; img.width = 52; img.height = 52; head.append(img); }
    const name = el("div");
    name.append(el("b", "", who), el("small", "", `Building with Claude, last ${label}`));
    head.append(name);
    if (state.rerender) {
      const tabs = el("div", "cc-tabs");
      tabs.setAttribute("role", "group");
      tabs.setAttribute("aria-label", "Time range");
      for (const [days, text] of SPANS) {
        const b = el("button", days === span ? "on" : "", text);
        b.type = "button";
        b.setAttribute("aria-pressed", String(days === span));
        b.addEventListener("click", () => state.rerender(days));
        tabs.append(b);
      }
      head.append(tabs);
    }
    const facts = el("dl", "facts");
    facts.append(fact(String(s.active), "active days"), fact(s.longest + "d", "longest streak"), fact(s.current + "d", "current streak"));
    if (gh) facts.append(fact(String(s.commits), "commits with Claude"));
    if (s.chats) facts.append(fact(s.chats.toLocaleString("en-US"), "messages to Claude"));
    if (s.tokens) facts.append(fact(fmt(s.tokens), "Claude Code tokens, incl. cached"));
    const pr = merged && merged[span];
    if (pr) facts.append(fact(String(pr.count), "pull requests merged into other projects"));
    wrap.append(head, awards(state), facts, grid(list));
    const legend = el("p", "cc-legend note");
    legend.append("Less ");
    for (let i = 0; i < 5; i++) legend.append(el("i", "l" + i));
    legend.append(" More");
    wrap.append(legend);
    if (commits.length) wrap.append(built(commits, login));

    const proof = el("p", "note");
    if (gh) {
      const q = `author:${login} "Co-Authored-By: Claude" author-date:>=${first}`;
      proof.append("Commits: public commits Claude co-wrote, from GitHub. ", link("See them", `https://github.com/search?type=commits&q=${encodeURIComponent(q)}`), ".");
      if (gh.capped && span === 365) proof.append(` The grid shows the latest ${gh.commits.length}.`);
    }
    if (laptop && laptop.url) proof.append(" Messages and tokens: self-reported, counted on their own computer from Claude Code and the claude.ai export. ", link("See the data", laptop.url), ".");
    if (pr) proof.append(" Pull requests merged into other people's projects (all of them, with or without Claude): ", link("see them on GitHub", pr.url), ".");
    wrap.append(proof);
    return wrap;
  }

  function wire(button) {
    button.addEventListener("click", async () => {
      try { await navigator.clipboard.writeText(button.dataset.copy); button.textContent = "Copied"; } catch { button.textContent = "Select and copy"; }
      setTimeout(() => { button.textContent = "Copy"; }, 1800);
    });
  }

  function share(login, gistId) {
    const page = `https://showmerit.com/claude/?u=${login}`;
    const rows = [["Link", page]];
    if (gistId) {
      const raw = `https://gist.githubusercontent.com/${login}/${gistId}/raw/${FILE}`;
      const badge = `https://img.shields.io/badge/dynamic/json?url=${encodeURIComponent(raw)}&query=%24.summary.activeDays&label=Claude%20Code%20active%20days&color=1a3fd0`;
      rows.push(["Badge for your GitHub README", `[![Claude Code active days](${badge})](${page})`]);
    } else {
      rows.push(["Badge for your GitHub README", `[![Built with Claude on ShowMerit](https://img.shields.io/badge/Built%20with%20Claude-ShowMerit-1a3fd0)](${page})`]);
    }
    const box = el("div", "cc-share");
    box.append(el("h3", "", "Share your card"));
    for (const [label, text] of rows) {
      const row = el("div", "cc-copy");
      const button = el("button", "button", "Copy");
      button.type = "button";
      button.dataset.copy = text;
      wire(button);
      row.append(el("small", "", label), el("code", "", text), button);
      box.append(row);
    }
    return box;
  }

  // Public commits with a "Co-Authored-By: Claude" line, newest first.
  async function claudeCommits(login) {
    const q = `author:${login} "Co-Authored-By: Claude" author-date:>=${since()}`;
    const commits = [];
    let total = 0;
    for (let page = 1; page <= PAGES; page++) {
      const r = await api(`search/commits?q=${encodeURIComponent(q)}&sort=author-date&order=desc&per_page=100&page=${page}`);
      if (r.status === 403 || r.status === 429) { if (page === 1) throw new Error("rate"); break; }
      if (!r.ok) { if (page === 1) return null; break; }
      const j = await r.json();
      total = Number(j.total_count) || 0;
      const items = j.items || [];
      for (const item of items) {
        const date = String(item.commit && item.commit.author && item.commit.author.date || "").slice(0, 10);
        const repo = String(item.repository && item.repository.full_name || "");
        const url = String(item.html_url || "");
        if (/^\d{4}-\d{2}-\d{2}$/.test(date) && repo && url.startsWith("https://github.com/")) {
          commits.push({ date, repo, url, title: String(item.commit.message || "").split("\n")[0].slice(0, 120) });
        }
      }
      if (commits.length >= total || !items.length) break;
    }
    return { commits, capped: total > commits.length };
  }

  async function laptopGist(login) {
    try {
      const r = await api(`users/${login}/gists?per_page=100`);
      if (!r.ok) return null;
      const g = (await r.json()).find((x) => x.files && x.files[FILE]);
      if (!g) return null;
      const full = await (await api(`gists/${g.id}`)).json();
      return { id: full.id, url: full.html_url, days: JSON.parse(full.files[FILE].content || "{}").days || [] };
    } catch { return null; }
  }

  async function mergedFor(login, days) {
    const from = iso(new Date(Date.now() - (days - 1) * 864e5));
    const q = `author:${login} is:pr is:merged merged:>=${from} -user:${login}`;
    try {
      const r = await api(`search/issues?q=${encodeURIComponent(q)}&per_page=1`);
      if (!r.ok) return null;
      const n = Number((await r.json()).total_count);
      return Number.isFinite(n) ? { count: n, url: `https://github.com/search?type=pullrequests&q=${encodeURIComponent(q)}` } : null;
    } catch { return null; }
  }

  async function merged(login) {
    const [a, b] = await Promise.all(SPANS.map(([days]) => mergedFor(login, days)));
    return a || b ? { [SPANS[0][0]]: a, [SPANS[1][0]]: b } : null;
  }

  // With no ?u= in the address, the page opens on the pinned card (the person who built ShowMerit). Its data is
  // fetched once a day when the site is built (/claude/pinned.json), so showing it costs visitors no GitHub lookups.
  const PINNED = "Abhimanyu9988";
  const KEEP = 10 * 60e3;                // a looked-up card is kept in this tab for 10 minutes

  async function gather(user) {
    const key = "cc:" + user.toLowerCase();
    try {
      const kept = JSON.parse(sessionStorage.getItem(key) || "null");
      if (kept && Date.now() - kept.at < KEEP) return kept.data;
    } catch { /* storage can be off; then just ask GitHub */ }
    const r = await api(`users/${user}`);
    if (r.status === 404) return { missing: true };
    if (r.status === 403 || r.status === 429) throw new Error("rate");
    if (!r.ok) throw new Error("down");
    const person = await r.json();
    const login = /^[a-z\d-]{1,39}$/i.test(person.login || "") ? person.login : user;
    const before = resetAt;
    const [gh, laptop, pr] = await Promise.all([claudeCommits(login), laptopGist(login), merged(login)]);
    const data = { login, avatar: person.avatar_url, gh, laptop, merged: pr };
    if (resetAt === before && gh) try { sessionStorage.setItem(key, JSON.stringify({ at: Date.now(), data })); } catch { /* fine without it */ }
    return data;
  }

  async function pinnedData() {
    try {
      const r = await fetch("/claude/pinned.json", { cache: "no-cache" });
      if (r.ok) { const d = await r.json(); if (d && d.login && d.gh) return d; }
    } catch { /* not built yet: look it up like any other card */ }
    return gather(PINNED);
  }

  async function lookup(user, pinned = false) {
    if (!/^[a-z\d](?:[a-z\d-]{0,37}[a-z\d])?$/i.test(user)) { say("Enter a GitHub username, such as torvalds."); return; }
    if (!pinned) window.goatcounter?.count?.({ path: "claude-card", title: "Claude card looked up", event: true });
    say("Finding the work Claude helped with on GitHub...");
    try {
      const data = pinned ? await pinnedData() : await gather(user);
      if (data.missing) { say(`There's no GitHub user called ${user}.`); return; }
      const { login, avatar, gh, laptop, merged: pr } = data;
      const hasCommits = gh && gh.commits.length > 0, hasLaptop = laptop && laptop.days.length > 0;
      if (!hasCommits && !hasLaptop) {
        say(`No public commits co-written with Claude for ${login} in the last 12 months yet. Claude Code adds a "Co-Authored-By: Claude" line to commits it helps with, so the card fills in as you push them.`);
        return;
      }
      const state = { who: login, login, avatar, gh: hasCommits ? gh : null, laptop: hasLaptop ? laptop : null, merged: pr, span: SPANS[0][0] };
      const recent = year([], [], SPANS[0][0])[0].date;     // start on 3 months, or 12 if nothing happened lately
      if (!(gh && gh.commits.some((c) => c.date >= recent)) && !(laptop && laptop.days.some((d) => String(d.date) >= recent))) state.span = SPANS[1][0];
      const sharing = share(login, hasLaptop ? laptop.id : null);
      const pin = pinned ? el("p", "cc-pin", "Pinned: the card of the person who built ShowMerit. Type your GitHub username above to see yours.") : null;
      state.rerender = (days) => { state.span = days; out.replaceChildren(...(pin ? [pin, card(state)] : [card(state), sharing])); };
      state.rerender(state.span);
      if (!pinned) history.replaceState(null, "", `?u=${encodeURIComponent(login)}`);
    } catch (err) {
      say(err && err.message === "rate" ? pause() : "Couldn't reach GitHub just now. Try again in a minute.");
    }
  }

  for (const button of document.querySelectorAll("[data-copy]")) wire(button);
  form.addEventListener("submit", (event) => { event.preventDefault(); lookup(input.value.trim().replace(/^@/, "")); });
  const start = new URLSearchParams(location.search).get("u");
  if (start) { input.value = start; lookup(start); } else lookup(PINNED, true);

})();
