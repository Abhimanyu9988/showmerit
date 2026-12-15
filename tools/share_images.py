"""Make the 1200x630 LinkedIn images into static/. Run locally when an article is added: python tools/share_images.py"""
import asyncio
import html
import json
import pathlib

import frontmatter
from playwright.async_api import async_playwright

ROOT = pathlib.Path(__file__).resolve().parent.parent
MONTHS = "Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec".split()
FONTS = (ROOT / "static/fonts").as_uri()


def card(title, name="", date="", hand=""):
    """A link preview on the same pad as the site: the printed title, and a handwritten line for the site's own cards."""
    size = 124 if len(title) < 34 else 100 if len(title) < 52 else 84 if len(title) < 72 else 70
    tick = '<svg viewBox="0 0 40 40"><path d="M6 22c3 2.500 6 6.500 8.500 11C19 22 26 12.500 36 5"/></svg>'
    note = f'<div class="hand">{tick}<span>{html.escape(hand)}</span></div>' if hand else ""
    return f"""<!doctype html><meta charset="utf-8"><style>
@font-face {{ font-family: D; src: url({FONTS}/zilla-slab-latin-700-normal.woff2); font-weight: 700; }}
@font-face {{ font-family: H; src: url({FONTS}/shantell-sans-latin-500-normal.woff2); }}
@font-face {{ font-family: B; src: url({FONTS}/libre-franklin-latin-500-normal.woff2); }}
* {{ box-sizing: border-box; }}
body {{ margin: 0; width: 1200px; height: 630px; color: #1f2b22; padding: 52px 60px 46px 84px; display: flex; flex-direction: column; justify-content: space-between; background: #fcfdf8; }}
body::before {{ content: ""; position: fixed; inset: 0; z-index: -1; background: linear-gradient(90deg, transparent 44px, #d98c82 44px 46px, transparent 46px 50px, #d98c82 50px 52px, transparent 52px), linear-gradient(#e6eedb 2px, transparent 2px) 0 0 / 42px 42px, linear-gradient(90deg, #e6eedb 2px, transparent 2px) 0 0 / 42px 42px; }}
h1 {{ font: 700 {size}px/1.04 D; margin: 0; text-wrap: balance; letter-spacing: -.01em; }}
.hand {{ font: 500 38px/1.3 H; color: #1f6a43; display: flex; align-items: center; gap: 20px; }}
.hand svg {{ width: 64px; height: 64px; flex: none; fill: none; stroke: #1f6a43; stroke-width: 4.5; stroke-linecap: round; stroke-linejoin: round; }}
.foot {{ display: flex; justify-content: space-between; align-items: baseline; font: 500 25px/1.3 B; color: #52604f; }}
.foot b {{ font: 700 40px/1 D; color: #1f2b22; }}
</style><h1>{html.escape(title)}</h1>{note}
<div class="foot"><b>ShowMerit</b><span>{html.escape(", ".join(t for t in (name, date) if t))}</span><span>showmerit.com</span></div>"""


async def main():
    profile = json.loads((ROOT / "data/profile.json").read_text())
    slug, name = profile["slug"], profile["name"]
    hand = "We run the guide, then show you the run."
    jobs = [(ROOT / "static/share.png", card("Enough with outdated docs.", hand=hand)),
            (ROOT / f"static/{slug}/share.png", card("Tech guides, tested.", f"By {name}", hand=hand))]
    for path in (ROOT / f"content/{slug}/articles").glob("*.md"):
        post = frontmatter.load(path)
        if post.get("keep_share_image"):
            continue
        date = str(post["date"])
        when = f"{MONTHS[int(date[5:7]) - 1]} {int(date[8:])}, {date[:4]}"
        jobs.append((ROOT / f"static/{slug}/articles/{path.stem}/share.png", card(post["title"], name, when)))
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


asyncio.run(main())
