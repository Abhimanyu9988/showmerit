// Join the team: sends the form to the team's own API (join/app.py) and shows the members who chose to show their name.
(() => {
  const form = document.getElementById("join-form");
  const api = form.dataset.api;
  const result = document.getElementById("join-result");
  const state = document.getElementById("join-state");
  const team = document.getElementById("team");
  const button = form.querySelector("button");
  const show = (node, text) => { node.textContent = text; node.hidden = false; };

  const query = new URLSearchParams(location.search);
  if (query.get("welcome")) show(state, "You're on the team. Welcome!");
  else if (query.get("left")) show(state, "You've left the team. You're welcome back anytime.");
  else if (query.get("link")) show(state, "That link has expired. Join again below and we'll send a fresh one.");
  else if (query.get("leave")) {
    show(state, "Leave the ShowMerit team? You'll stop getting team emails.");
    const leave = Object.assign(document.createElement("button"), { className: "button", type: "button", textContent: "Leave the team" });
    state.after(leave);
    leave.addEventListener("click", async () => {
      leave.disabled = true;
      try {
        const response = await fetch(`${api}/leave?t=${encodeURIComponent(query.get("leave"))}`, { method: "POST" });
        show(state, response.ok ? "You've left the team. You're welcome back anytime." : "That didn't work. Please try again.");
        if (response.ok) leave.remove();
      } catch {
        show(state, "We couldn't reach the team just now. Please try again in a minute.");
      } finally {
        leave.disabled = false;
      }
    });
  }

  form.addEventListener("submit", async (event) => {
    event.preventDefault();
    button.disabled = true;
    const data = {
      email: form.email.value.trim(),
      name: form.name.value.trim(),
      show_name: form.show_name.checked,
      note: form.note.value.trim(),
      website: form.website.value,
    };
    try {
      const response = await fetch(`${api}/join`, {
        method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(data),
      });
      const found = await response.json().catch(() => ({}));
      show(result, found.message || "Something went wrong. Please try again.");
      if (response.ok) form.reset();
    } catch {
      show(result, "We couldn't reach the team just now. Please try again in a minute.");
    } finally {
      button.disabled = false;
    }
  });

  fetch(`${api}/members`).then((r) => (r.ok ? r.json() : { names: [] })).then(({ names = [] }) => {
    if (!names.length) {
      team.replaceWith(Object.assign(document.createElement("p"), { className: "note", textContent: "Be the first name here." }));
      return;
    }
    team.replaceChildren(...names.map((name) => Object.assign(document.createElement("li"), { textContent: name })));
  }).catch(() => {});
})();
