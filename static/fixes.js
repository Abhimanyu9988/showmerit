// "Tell me when it's fixed": sends an email address and one bug's id to the team's own API (join/app.py). No cookies, nothing stored here.
(() => {
  const show = (node, text) => { node.textContent = text; node.hidden = false; };
  const state = document.getElementById("fix-state");
  if (state && new URLSearchParams(location.search).get("waiting")) show(state, "You're set. We'll email you once, when the fix is out.");
  for (const form of document.querySelectorAll(".fix-form")) {
    const result = form.parentElement.querySelector(".join-state");
    const button = form.querySelector("button");
    form.addEventListener("submit", async (event) => {
      event.preventDefault();
      button.disabled = true;
      try {
        const response = await fetch(`${form.dataset.api}/join`, {
          method: "POST", headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ email: form.email.value.trim(), topic: form.dataset.topic, website: form.website.value }),
        });
        const found = await response.json().catch(() => ({}));
        show(result, found.message || "Something went wrong. Please try again.");
        if (response.ok) form.reset();
      } catch {
        show(result, "We couldn't reach the list just now. Please try again in a minute.");
      } finally {
        button.disabled = false;
      }
    });
  }
})();
