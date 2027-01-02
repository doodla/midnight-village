"""The browser's side of `just speed-lab` (lab.sh): opens /speed?auto=1 on a phone-sized
page, waits for the run's own JSON (`window.mvSpeedRun`) and prints it. Anything the page
asked of another address fails the run."""

import argparse
import json
import sys
import time
from pathlib import Path
from urllib.parse import urlsplit

from playwright.sync_api import sync_playwright

# No graphics chip here: Chrome draws in software, far slower than a phone.
ARGS = ["--no-sandbox", "--enable-unsafe-swiftshader", "--ignore-gpu-blocklist"]


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--app", required=True)
    parser.add_argument("--chrome")
    parser.add_argument("--renderer", choices=["wasm", "js"], default="wasm")
    parser.add_argument(
        "--pictures", type=Path, help="a folder for the start and result pages"
    )
    parser.add_argument(
        "--within", type=int, default=1200, help="seconds to wait for the result"
    )
    parser.add_argument(
        "--ratio",
        type=float,
        default=2.625,
        help="pixels to a point: 0.5 draws the same screens small enough to be quick here",
    )
    parser.add_argument(
        "--screen", default="411x915", help="the phone's size in points: 320x568"
    )
    args = parser.parse_args()
    width, height = map(int, args.screen.split("x"))
    renderer = "&renderer=js" if args.renderer == "js" else ""
    elsewhere, errors = [], []
    with sync_playwright() as play:
        browser = play.chromium.launch(executable_path=args.chrome, args=ARGS)
        context = browser.new_context(
            viewport={"width": width, "height": height},
            device_scale_factor=args.ratio,
            is_mobile=True,
            has_touch=True,
        )

        def asked(url):
            at = urlsplit(url)
            if (
                at.scheme not in ("blob", "data")
                and at.netloc != urlsplit(args.app).netloc
            ):
                elsewhere.append(url)

        context.on("request", lambda request: asked(request.url))
        page = context.new_page()
        page.on("websocket", lambda ws: asked(ws.url))
        page.on("pageerror", lambda error: errors.append(str(error)))
        if args.pictures:
            args.pictures.mkdir(parents=True, exist_ok=True)
            page.goto(f"{args.app}/speed?{renderer}")
            page.wait_for_timeout(15000)
            page.screenshot(path=args.pictures / "start.png")
        page.goto(f"{args.app}/speed?auto=1{renderer}")
        until = time.monotonic() + args.within
        said = None
        while said is None and time.monotonic() < until:
            page.wait_for_timeout(1000)
            said = page.evaluate("window.mvSpeedRun ?? null")
        if args.pictures:
            page.wait_for_timeout(3000)
            page.screenshot(path=args.pictures / "result.png")
        browser.close()
    print(said or f"no result within {args.within} s")
    for url in elsewhere:
        print(f"asked another address: {url}", file=sys.stderr)
    for error in errors:
        print(f"page error: {error}", file=sys.stderr)
    return 3 if elsewhere or said is None or "stopped" in json.loads(said) else 0


if __name__ == "__main__":
    sys.exit(main())
