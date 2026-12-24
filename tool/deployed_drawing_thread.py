"""The app's drawing thread on the live app, a step of tool/deployed_check.py.

The app's page, and a table's link, are cross-origin isolated (frontend/vercel.json):
without it the app still draws with WebAssembly, but on the page's main thread, not on
its own drawing thread. Every file the deployed page's `_flutter.buildConfig` names is
served and is what it claims: the WebAssembly build (main.dart.wasm, main.dart.mjs and
its skwasm engine), and the JavaScript build a phone falls back to (main.dart.js and
CanvasKit), never the app's page in their place.

The copies the page asks for compressed (`MV_PACKED`, frontend/web/flutter_bootstrap.js)
arrive as the build made them, asked for as a browser does. Otherwise the app still opens, on
the plain files, and a first visit downloads more than it did without them. An ETag that is not
the file's MD5 is only said: a phone then does not keep the copy its first visit loaded.
"""

import hashlib
import json
import re

ISOLATED = {
    "Cross-Origin-Embedder-Policy": "credentialless",
    "Cross-Origin-Opener-Policy": "same-origin",
}
WASM = b"\0asm"
BROWSER = {"Accept": "*/*", "Accept-Encoding": "gzip, deflate, br, zstd"}
CONFIG = "_flutter.buildConfig = "
ENGINE = {
    "skwasm": ("skwasm", "skwasm_heavy"),
    "canvaskit": ("canvaskit", "chromium/canvaskit"),
}
WHO = {"dart2wasm": "the WebAssembly build", "dart2js": "the JavaScript build"}


def build_config(raw: bytes) -> dict | None:
    """The `_flutter.buildConfig` the page sets, or None."""
    text = raw.decode("utf-8", "replace")
    at = text.find(CONFIG)
    if at < 0:
        return None
    try:
        config, _ = json.JSONDecoder().raw_decode(text, at + len(CONFIG))
    except ValueError:
        return None
    return config if isinstance(config, dict) else None


def packed(page: bytes) -> list[str]:
    """The files the page asks for compressed: none on a deploy from before there were any."""
    names = re.search(rb"var MV_PACKED = (\[.*?\]);", page, re.DOTALL)
    return json.loads(names[1]) if names else []


def check_packed(app, page, call, failed):
    names = packed(page)
    if not names:
        return
    _, _, worker = call("GET", f"{app}/flutter_service_worker.js")
    for name in names:
        url = f"{app}/{name}.br"
        made = re.search(
            rb'"' + re.escape(name).encode() + rb'\.br": "([0-9a-f]+)"', worker
        )
        status, got, raw = call("GET", url, headers=BROWSER)
        said = (got.get("Content-Type"), got.get("Content-Encoding"))
        if status != 200 or said != ("application/wasm", "br"):
            raise failed(
                f"the compressed WebAssembly: GET {url} answered {status} {said}, wanted"
                " application/wasm, br (frontend/vercel.json)"
            )
        if (
            not made
            or hashlib.md5(raw, usedforsecurity=False).hexdigest() != made[1].decode()
        ):
            raise failed(
                f"the compressed WebAssembly: GET {url} sent {len(raw)} bytes that are not the"
                " build's file: the host compressed it again, or serves another build's"
            )
        if made[1].decode() not in (tag := got.get("ETag") or ""):
            print(
                f"note  {url} has the ETag {tag or 'none'}, not its MD5: the worker"
                " (`keep`) does not keep a first visit's copy, so it is downloaded again at the"
                " second visit"
            )


def files(app: str, config: dict, failed) -> list[tuple[str, str, bool]]:
    """(who, url, is WebAssembly) of each file the config names, the WebAssembly build's first."""
    base = (
        f"{app}/canvaskit"
        if config.get("useLocalCanvasKit")
        else f"https://www.gstatic.com/flutter-canvaskit/{config.get('engineRevision')}"
    )
    builds = config.get("builds") or []
    found = []
    for target, who in WHO.items():
        build = next((b for b in builds if b.get("compileTarget") == target), None)
        if build is None:
            raise failed(
                f"the app's page names no {target} build in its _flutter.buildConfig"
                f" {builds}: the deploy is not `flutter build web --wasm`"
                " (frontend/tool/vercel_build.sh)"
            )
        for key in ("mainWasmPath", "jsSupportRuntimePath", "mainJsPath"):
            if key in build:
                found.append((who, f"{app}/{build[key]}", key == "mainWasmPath"))
        for name in ENGINE.get(build.get("renderer"), ()):
            found.append((who, f"{base}/{name}.js", False))
            found.append((who, f"{base}/{name}.wasm", True))
    return found


def check(app, call, failed):
    """Raises `failed` (deployed_check.Failed) at the first page or file answered otherwise."""
    page = b""
    for path in ("/", "/join/ABCD"):
        status, got, raw = call("GET", f"{app}{path}", headers={"Accept": "text/html"})
        if status != 200 or b"flutter" not in raw.lower():
            raise failed(
                f"the app: GET {app}{path} answered {status} and is not the app's page"
            )
        page = page or raw
        seen = {k: got.get(k) for k in sorted(ISOLATED) if got.get(k) is not None}
        if seen != ISOLATED:
            raise failed(
                f"the app: GET {app}{path} has the headers {seen}, wanted {ISOLATED}"
                " (frontend/vercel.json): without them the app still draws with"
                " WebAssembly, but on the page's main thread, not on its own drawing thread"
            )
    config = build_config(page)
    if config is None:
        raise failed(
            f"the app: GET {app}/ has no _flutter.buildConfig: Flutter's loader cannot"
            " start either build"
        )
    for who, url, wasm in files(app, config, failed):
        status, got, raw = call("GET", url, headers={"Accept": "*/*"})
        kind = got.get("Content-Type", "") if got else ""
        if wasm and (status != 200 or not raw.startswith(WASM)):
            raise failed(
                f"{who}: GET {url} answered {status} {raw[:16]!r}, wanted WebAssembly"
            )
        if not wasm and (
            status != 200 or "text/html" in kind or raw.lstrip()[:1] == b"<"
        ):
            raise failed(
                f"{who}: GET {url} answered {status} {kind or 'no content type'}"
                f" {raw[:16]!r}, wanted its JavaScript, not the app's page"
            )
    check_packed(app, page, call, failed)
