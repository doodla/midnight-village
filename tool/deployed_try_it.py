"""The try-it links on the live app, a step of tool/deployed_check.py.

Each link of the one list in frontend/tool/try_it_build.sh (/next/, /next-msaa/, ...)
answers its page, and a table's link under it too, with exactly the headers its line
declares; the app's own page has none of them (only /next is cross-origin isolated).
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


def check(app, call, failed):
    """Raises `failed` (deployed_check.Failed) at the first page answered otherwise."""
    pages = [("/", {})]
    for name, headers in links():
        pages += [(f"/{name}/", headers), (f"/{name}/join/ABCD", headers)]
    keys = set(ISOLATION).union(*(h for _, h in pages))
    for path, wanted in pages:
        status, got, raw = call("GET", f"{app}{path}", headers={"Accept": "text/html"})
        if status != 200 or b"flutter" not in raw.lower():
            raise failed(f"GET {app}{path} answered {status} and is not the app's page")
        seen = {k: got.get(k) for k in sorted(keys) if got.get(k) is not None}
        if seen != wanted:
            raise failed(
                f"GET {app}{path} has the headers {seen}, wanted {wanted}"
                " (frontend/vercel.json against the list in frontend/tool/try_it_build.sh)"
            )
