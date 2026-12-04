# Guard file: a change here needs its line in the pull request (tool/guard_edits.py).
"""frontend/vercel.json as Vercel compiles it (frontend/tool/web_smoke/routes.test.cjs,
with Vercel's own `@vercel/routing-utils`), on every pull request: app routes get the app,
a missing file is a 404, the try-it links (frontend/tool/try_it_build.sh) leave every other
address answered as before, each has its rewrite and only its declared headers, the default
app is cross-origin isolated everywhere but its Android files, and an old /next/ address
redirects to the same place in the app.

routing-utils comes from frontend/tool/web_smoke/node_modules (`just web-smoke-setup`) or,
when that is not there, is installed once at the version that recipe pins into a cache
outside the checkout (GitHub's backend job, a copy of the tree).

Run with: uv run --no-project python -m unittest discover -s .claude/guardrails/tests
"""

import fcntl
import json
import os
import re
import shutil
import subprocess
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
SMOKE = ROOT / "frontend" / "tool" / "web_smoke"
PACKAGE = "@vercel/routing-utils"


def pinned() -> str:
    text = (ROOT / "frontend" / "justfile").read_text()
    found = re.findall(re.escape(PACKAGE) + r"@([0-9][0-9.]*)", text)
    if len(found) != 1:
        raise RuntimeError(
            f"frontend/justfile pins {PACKAGE} {len(found)} times, not once"
        )
    return found[0]


def installed(modules: Path, version: str) -> bool:
    manifest = modules / PACKAGE / "package.json"
    return manifest.is_file() and json.loads(manifest.read_text())["version"] == version


def node_path(version: str) -> str | None:
    """The NODE_PATH that makes routing-utils at `version` loadable, None when the one beside
    the smoke is it."""
    if installed(SMOKE / "node_modules", version):
        return None
    cache = Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache")
    folder = cache / "midnight-village" / f"routing-utils-{version}"
    folder.mkdir(parents=True, exist_ok=True)
    with open(folder / ".lock", "w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        if not installed(folder / "node_modules", version):
            subprocess.run(
                [
                    "npm",
                    "install",
                    "--no-save",
                    "--no-audit",
                    "--no-fund",
                    "--prefix",
                    str(folder),
                    f"{PACKAGE}@{version}",
                ],
                check=True,
                capture_output=True,
            )
    return str(folder / "node_modules")


class VercelJsonAsVercelCompilesIt(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        if not shutil.which("node") or not shutil.which("npm"):
            raise RuntimeError(
                "node and npm are needed to compile vercel.json as Vercel does"
            )
        found = node_path(pinned())
        cls.env = dict(os.environ, **({"NODE_PATH": found} if found else {}))

    def test_the_routes_vercel_compiles_answer_as_the_app_needs(self):
        done = subprocess.run(
            ["node", "--test", "routes.test.cjs"],
            cwd=SMOKE,
            env=self.env,
            capture_output=True,
            text=True,
        )
        failed = [
            line
            for line in done.stdout.splitlines()
            if "not ok" in line or "Error" in line
        ]
        self.assertEqual(
            done.returncode,
            0,
            "frontend/tool/web_smoke/routes.test.cjs failed:\n"
            + "\n".join(failed[:20])
            + "\n"
            + done.stdout[-3000:]
            + done.stderr[-1500:],
        )


if __name__ == "__main__":
    unittest.main()
