"""Screenshots of the lab's own Argo CD web page (run.sh calls it when SCREENSHOTS=1). Needs playwright and Chrome.
   python screenshots.py <url> <folder> <step> [app]   the Applications page, and with an app its page and its conditions"""
import pathlib
import sys

from playwright.sync_api import sync_playwright

url, folder, step, app = sys.argv[1], pathlib.Path(sys.argv[2]), sys.argv[3], (sys.argv[4:] or [None])[0]
with sync_playwright() as p:
    browser = p.chromium.launch(channel="chrome")
    page = browser.new_page(viewport={"width": 1280, "height": 720}, device_scale_factor=2, ignore_https_errors=True)
    page.goto(f"{url}/applications?view=tiles", wait_until="domcontentloaded")
    page.wait_for_selector("text=remote", timeout=60000)
    page.wait_for_timeout(3000)
    page.screenshot(path=str(folder / f"argocd-{step}-apps.png"))
    if app:
        page.goto(f"{url}/applications/argocd/{app}", wait_until="domcontentloaded")
        page.wait_for_timeout(6000)
        page.screenshot(path=str(folder / f"argocd-{step}-{app}.png"))
        page.goto(f"{url}/applications/argocd/{app}?conditions=true", wait_until="domcontentloaded")
        page.wait_for_timeout(5000)
        page.screenshot(path=str(folder / f"argocd-{step}-{app}-conditions.png"))
    browser.close()
