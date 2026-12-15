// Workshop sign-up: shows the start in the visitor's own time zone, and sends the form to the team's API (join/app.py).
(() => {
  const when = document.getElementById("workshop-local");
  const start = new Date(when.dataset.start);
  const zone = Intl.DateTimeFormat().resolvedOptions().timeZone;
  when.textContent = `For you that's ${start.toLocaleString([], { weekday: "long", day: "numeric", month: "long", hour: "2-digit", minute: "2-digit" })}${zone ? ` (${zone.replaceAll("_", " ")})` : ""}.`;
  when.hidden = false;

  const form = document.getElementById("workshop-form");
  if (!form) return;                                   // the session is over, so there is no form
  const result = document.getElementById("workshop-result");
  const button = form.querySelector("button");
  const show = (text) => { result.textContent = text; result.hidden = false; };
  form.addEventListener("submit", async (event) => {
    event.preventDefault();
    button.disabled = true;
    const wish = form.note.value.trim();
    const data = {
      email: form.email.value.trim(),
      name: form.name.value.trim(),
      show_name: false,
      note: `${form.dataset.label}: ${wish || "signed up"}`,
      website: form.website.value,
    };
    try {
      const response = await fetch(`${form.dataset.api}/join`, {
        method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(data),
      });
      const found = await response.json().catch(() => ({}));
      show(response.ok ? "Nearly there. If you're new here, tap the link in the email we just sent. Already on the ShowMerit team? You're all set."
        : found.message || "Something went wrong. Please try again.");
      if (response.ok) form.reset();
    } catch {
      show("We couldn't save that just now. Please try again in a minute.");
    } finally {
      button.disabled = false;
    }
  });
})();
