"""Screenshots of the lab's own web pages (run.sh calls it when SCREENSHOTS=1). Needs playwright and Chrome.
   python screenshots.py traefik  <port> <folder> <step>   Traefik's dashboard: the routes it knows
   python screenshots.py headlamp <port> <folder> <step>   Headlamp: Helm's release Secrets and the pods in kube-system"""
import pathlib
import sys

from playwright.sync_api import sync_playwright

page_of, port, folder, step = sys.argv[1], sys.argv[2], pathlib.Path(sys.argv[3]), sys.argv[4]
with sync_playwright() as p:
    browser = p.chromium.launch(channel="chrome", args=["--host-resolver-rules=MAP traefik.example 127.0.0.1"])
    page = browser.new_page(viewport={"width": 1280, "height": 720}, device_scale_factor=2)
    if page_of == "traefik":
        page.goto(f"http://traefik.example:{port}/dashboard/#/http/routers", wait_until="domcontentloaded")
        page.wait_for_timeout(6000)
        page.screenshot(path=str(folder / f"traefik-{step}-routers.png"))
    else:
        for name in ("secrets", "pods"):
            page.goto(f"http://127.0.0.1:14466/c/default/{name}?namespace=kube-system", wait_until="domcontentloaded")
            page.wait_for_timeout(6000)
            if name == "secrets":               # Headlamp hides Helm's release Secrets until you ask for them
                page.get_by_text("Hide Helm Secrets").click()
                page.wait_for_timeout(2000)
            page.screenshot(path=str(folder / f"headlamp-{step}-{name}.png"))
    browser.close()
