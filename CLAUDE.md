# ShowMerit rules

- Every number on a page must match the items shown, and every claim needs a proof link.
- No invented users, counts, logos or testimonials. No scores, rankings or visa language.
- The owner's tracker stays off public pages.
- Name only sources that really import.
- The main page is about tested claims, not people: no profile page (Abhi, 15 Dec 2026). Its counts come from the checks page and from /issues-found/.
- The Claude card's username lookup runs in the visitor's browser and saves nothing.
- Run `python build.py && python tools/check.py` before pushing.
- Never commit credentials. Sign-up and passwords can't run on GitHub Pages; Join the team runs on AWS (`join/`).
- Never show member emails or notes on a page. Only names members chose to show.
- Every problem our tests find in someone else's software or docs goes in `data/issues-found.json` (Abhi, 17 Dec 2026: "save it on our website always so we can show how many issues we have found due to regular testing. Thats our main project"). It needs two sightings in our runs or the project's own fix, our public proof, and the project's issue or pull request. Never list a private security report.
- When you change an Explained page's text (content/explained/), set `updated:` in its front matter to that day; `date:` stays the day it went live. The page, its schema and the sitemap show these days.
- `/labs/` lists every finished lab (Abhi, 22 Dec 2026). A lab with an article shows by itself; a finished lab without one needs its folder in `labs/` on main and an entry in `data/labs.json` (one result line that its README backs, and its run), after the 3-AI check. The old Rechecks page forwards there.
