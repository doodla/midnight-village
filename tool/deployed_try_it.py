"""The try-it links on the live app, a step of tool/deployed_check.py.

Each link of the one list in frontend/tool/try_it_build.sh (/next/, /next-msaa/, ...)
answers its own page (its <base href>, not the app's), and a table's link under it too,
with exactly the headers its line declares, and its commit.txt names the deployed commit:
a link whose build failed (the app deploys without it) fails here, by name. The app's own
page has none of the links' headers (only /next is cross-origin isolated).
"""

import json
import re
from pathlib import Path

LIST = Path(__file__).resolve().parents[1] / "frontend" / "tool" / "try_it_build.sh"
ISOLATION = ("Cross-Origin-Opener-Policy", "Cross-Origin-Embedder-Policy")


def links(text: str | None = None) -> list[tuple[str, dict[str, str]]]:
    """(name, the headers its line declares) of each try-it link."""
    text = LIST.read_text() if text is None else text
    body = re.search(r"^links=\(\n(.*?)^\)", text, re.M | re.S)
    if not body:
        raise ValueError(f"{LIST} has no links=( ... ) list")
    found = []
    for line in body.group(1).splitlines():
        if not line.strip():
            continue
        name, _flags, headers = (f.strip() for f in json.loads(line.strip()).split("|"))
        pairs = (h.split(":", 1) for h in headers.split(";") if h.strip())
        found.append((name, {k.strip(): v.strip() for k, v in pairs}))
    return found


def check(app, call, failed, commit=None):
    """Raises `failed` (deployed_check.Failed) at the first page answered otherwise.
    `commit`: the deployed one; None holds the links to the app's own /commit.txt."""
    if commit is None:
        status, _, raw = call("GET", f"{app}/commit.txt")
        if status != 200:
            raise failed(
                f"GET {app}/commit.txt answered {status}: no commit to hold the links to"
            )
        commit = raw.decode("utf-8", "replace").strip()
    pages = [("the app", "/", "/", {})]
    for name, headers in links():
        link = f"the try-it link /{name}/"
        pages += [
            (link, f"/{name}/", f"/{name}/", headers),
            (link, f"/{name}/join/ABCD", f"/{name}/", headers),
        ]
    keys = set(ISOLATION).union(*(h for *_, h in pages))
    for who, path, base, wanted in pages:
        status, got, raw = call("GET", f"{app}{path}", headers={"Accept": "text/html"})
        if status != 200 or b"flutter" not in raw.lower():
            raise failed(
                f"{who}: GET {app}{path} answered {status} and is not the app's page"
            )
        if f'<base href="{base}">'.encode() not in raw:
            raise failed(
                f'{who}: GET {app}{path} is not its own page (no <base href="{base}">):'
                " another build's page answers at its address"
            )
        seen = {k: got.get(k) for k in sorted(keys) if got.get(k) is not None}
        if seen != wanted:
            raise failed(
                f"{who}: GET {app}{path} has the headers {seen}, wanted {wanted}"
                " (frontend/vercel.json against the list in frontend/tool/try_it_build.sh)"
            )
    for name, _ in links():
        status, _, raw = call("GET", f"{app}/{name}/commit.txt")
        served = raw.decode("utf-8", "replace").strip()
        if status != 200 or served != commit:
            raise failed(
                f"the try-it link /{name}/: GET {app}/{name}/commit.txt answered {status}"
                f" {served[:40]!r}, wanted {commit[:10]}, the deployed commit: its build failed"
                " or was left out (TRY-IT FAILED in Vercel's build log)"
            )
