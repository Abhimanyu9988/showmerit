"""Screenshots of the lab's own Traefik dashboard (run.sh calls it when SCREENSHOTS=1). Needs playwright and Chrome.
   python screenshots.py <port> <folder> <step>"""
import pathlib
import sys

from playwright.sync_api import sync_playwright

port, folder, step = sys.argv[1], pathlib.Path(sys.argv[2]), sys.argv[3]
with sync_playwright() as p:
    browser = p.chromium.launch(channel="chrome", args=["--host-resolver-rules=MAP traefik.example 127.0.0.1"])
    page = browser.new_page(viewport={"width": 1280, "height": 720}, device_scale_factor=2)
    page.goto(f"http://traefik.example:{port}/dashboard/#/http/routers", wait_until="domcontentloaded")
    page.wait_for_timeout(6000)
    page.screenshot(path=str(folder / f"traefik-{step}-routers.png"))
    browser.close()
