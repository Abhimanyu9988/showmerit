# ShowMerit

Enough with outdated docs: tech guides run in a lab before they're published, and run again on newer versions, with a link to each run. Live at showmerit.com.

- `data/` holds the author's details and the lab results.
- `content/` holds articles.
- `static/` holds styles, fonts and images.
- `build.py` builds the site, and `tools/check.py` stops a broken build from going live.
- `tools/refresh.py` updates the lab results and the pinned Claude card each day.
- `data/rechecks.json` holds each lab's latest recheck, copied each day from the pipeline repo's analytics branch by `tools/rechecks.py`. Each article shows it, linked to the run.
- `tools/share_images.py` makes the LinkedIn images when an article is added.
- `join/` is Joinbox, the open-source Join the team service (its own README and MIT license). `deploy/join/` is ShowMerit's copy, applied by `.github/workflows/join.yml`, which also emails members when a recheck finds a broken lab (`tools/join_alerts.py`). The page stays hidden until `data/join.json` holds the live API address.

Fonts are Zilla Slab, Shantell Sans, Libre Franklin and IBM Plex Mono, under the SIL Open Font License.

To build locally: `pip install -r requirements.txt && python build.py && python tools/check.py`
