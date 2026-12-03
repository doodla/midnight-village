#!/usr/bin/env -S uv run --quiet --script
# /// script
# requires-python = ">=3.12"
# dependencies = []
# ///
"""Python tooling is Astral's: uv runs it, ruff lints and formats, ty checks types.

    tool/astral_only.py [root]   fail on a tool they replaced, wherever it is named

Every tracked or new text file is read, but those in SKIPPED. Flagged:
- pyrefly, mypy, pyright and flake8, under any name: a command, a dependency, a config
  section, an ignore comment, a sentence in the notes;
- isort, but ruff's own `lint.isort` settings;
- black as a command, a dependency or a config section (the word is a colour too);
- a pip install that uv does not run;
- a config file only those tools read.
"""

import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SKIPPED = (
    "tool/astral_only.py",
    ".claude/guardrails/tests/test_astral_only.py",
)
FIX = "Fix: use ruff (lint, format), ty (types) or uv (run, install) instead."
PATTERNS = (
    (
        ("pyrefly", "mypy", "pyright", "flake8"),
        re.compile(r"\b(pyrefly|mypy|pyright|flake8)\b", re.I),
        "names {}",
    ),
    (("isort",), re.compile(r"(?<!lint\.)\bisort\b", re.I), "names {}"),
    (
        ("black",),
        re.compile(
            r"(\b(uv run|uvx|pipx run|-m)[ \t]+black\b"
            r"|^[ \t]*(-[ \t]*run:[ \t]*)?black[ \t]+(--|\.|\w+/)"
            r"|\[tool\.black\]|[\"']black[ \t]*[=<>~!]|\bpsf/black\b)",
            re.M,
        ),
        "runs or sets up black",
    ),
    (
        ("pip",),
        re.compile(r"(?<!uv )\bpip3?[ \t]+install\b|\bpython3?[ \t]+-m[ \t]+pip\b"),
        "installs with pip, not uv",
    ),
)
CONFIG_FILES = frozenset(
    {
        ".flake8",
        "mypy.ini",
        ".mypy.ini",
        "pyrightconfig.json",
        "pyrefly.toml",
        ".isort.cfg",
    }
)


def files(root: Path) -> list[str]:
    out = subprocess.run(
        [
            "git",
            "-C",
            str(root),
            "ls-files",
            "--cached",
            "--others",
            "--exclude-standard",
        ],
        capture_output=True,
        text=True,
        check=True,
    ).stdout
    return [p for p in out.splitlines() if p and p not in SKIPPED]


def findings(root: Path) -> list[str]:
    found = []
    for path in files(root):
        if Path(path).name in CONFIG_FILES:
            found.append(f"{path}: a replaced tool's config file. {FIX}")
            continue
        try:
            text = (root / path).read_text()
        except (UnicodeDecodeError, IsADirectoryError, FileNotFoundError):
            continue
        lines: dict[int, str] = {}
        low = text.lower()
        for keys, pattern, what in PATTERNS:
            if not any(key in low for key in keys):
                continue
            for match in pattern.finditer(text):
                number = text.count("\n", 0, match.start()) + 1
                lines.setdefault(number, what.format(f"`{match.group(0)}`"))
        found += [f"{path}:{n}: {said}. {FIX}" for n, said in sorted(lines.items())]
    return found


def main(argv: list[str]) -> int:
    root = Path(argv[0]) if argv else ROOT
    found = findings(root)
    for line in found:
        print(line)
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
