"""Make the 1200x630 LinkedIn images into static/. All of them: python tools/share_images.py
One article, and nothing else: python tools/share_images.py --only <slug>. That refuses an article with keep_share_image,
whose picture is a real screenshot. Run it after the title and date are final."""
import asyncio
import html
import json
import pathlib
import re
import sys

import frontmatter
from playwright.async_api import async_playwright

ROOT = pathlib.Path(__file__).resolve().parent.parent
MONTHS = "Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec".split()
FONTS = (ROOT / "static/fonts").as_uri()
BACKGROUND = re.search(r"--brand: (#[0-9a-f]{6})", (ROOT / "static/style.css").read_text())[1]


def card(title, name="", date=""):
    """A link preview like the site: the title in white on the site's one brand color."""
    size = 128 if len(title) < 34 else 100 if len(title) < 52 else 82 if len(title) < 72 else 68
    return f"""<!doctype html><meta charset="utf-8"><style>
@font-face {{ font-family: F; src: url({FONTS}/libre-franklin-latin-700-normal.woff2); font-weight: 700; }}
@font-face {{ font-family: F; src: url({FONTS}/libre-franklin-latin-500-normal.woff2); font-weight: 500; }}
* {{ box-sizing: border-box; }}
body {{ margin: 0; width: 1200px; height: 630px; padding: 54px 60px 46px; display: flex; flex-direction: column; justify-content: space-between; background: {BACKGROUND}; color: #fff; font: 500 26px/1.3 F; }}
h1 {{ font: 700 {size}px/1.04 F; margin: 0; text-wrap: balance; letter-spacing: -.025em; }}
div {{ display: flex; justify-content: space-between; align-items: baseline; }}
b {{ font-size: 36px; }}
</style><h1>{html.escape(title)}</h1>
<div><b>ShowMerit</b><span>{html.escape(", ".join(t for t in (name, date) if t))}</span></div>"""


def only_slug(argv):
    """The slug after --only, or None for every image. Anything else stops before a file is touched."""
    if not argv:
        return None
    if len(argv) != 2 or argv[0] != "--only" or not re.fullmatch(r"[a-z0-9][a-z0-9-]{0,119}", argv[1]):
        raise SystemExit("usage: python tools/share_images.py [--only <article slug>]")
    return argv[1]


async def main(only=None):
    profile = json.loads((ROOT / "data/profile.json").read_text())
    slug, name = profile["slug"], profile["name"]
    jobs = [(ROOT / "static/share.png", card("Enough with outdated docs.")),
            (ROOT / f"static/{slug}/share.png", card("Tech guides, tested.", f"By {name}")),
            (ROOT / "static/tools/kubernetes-1-38-feature-gates/share.png", card("Which feature gates did Kubernetes 1.38 remove?", "Check your config"))]
    for path in (ROOT / f"content/{slug}/articles").glob("*.md"):
        post = frontmatter.load(path)
        if post.get("keep_share_image"):
            continue
        date = str(post["date"])
        when = f"{MONTHS[int(date[5:7]) - 1]} {int(date[8:])}, {date[:4]}"
        jobs.append((ROOT / f"static/{slug}/articles/{path.stem}/share.png", card(post["title"], name, when)))
    if only:
        jobs = [(target, markup) for target, markup in jobs if target.parent == ROOT / f"static/{slug}/articles/{only}"]
        if len(jobs) != 1:
            raise SystemExit(f"{only}: no such article, or it keeps its own picture (keep_share_image)")
    async with async_playwright() as p:
        browser = await p.chromium.launch()
        page = await browser.new_page(viewport={"width": 1200, "height": 630})
        scratch = ROOT / ".share.html"
        for target, markup in jobs:
            target.parent.mkdir(parents=True, exist_ok=True)
            scratch.write_text(markup)
            await page.goto(scratch.as_uri())
            await page.evaluate("document.fonts.ready")
            await page.screenshot(path=str(target))
        scratch.unlink()
        await browser.close()
    print(f"Made {len(jobs)} images")


if __name__ == "__main__":
    asyncio.run(main(only_slug(sys.argv[1:])))
