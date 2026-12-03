#!/usr/bin/env -S uv run --quiet --script
# /// script
# requires-python = ">=3.12"
# dependencies = []
# ///
"""Python tooling is Astral's: uv runs it, ruff lints and formats, ty checks types.

    tool/astral_only.py [--all | --base REF] [root]   fail on a tool they replaced

Read: every text file this change touched since the commit it was built on
(tool/change_base.py, as tool/check_file_sizes.py does), new files included; `--all`, or
a repository with no commit, reads every tracked or new file. The commit-time run judges
only the change. The guardrail test `test_this_repo_passes` runs `--all` over the whole
tree on every guardrail run (GitHub's Backend Checks too), so a mention that reaches main
some other way turns later runs red until it is removed. Files in SKIPPED are never read. Flagged:
- pyrefly, mypy, pyright and flake8, under any name: a command, a dependency, a config
  section, an ignore comment, a sentence in the notes;
- isort, but ruff's own `lint.isort` settings;
- black as a command, a dependency or a config section (the word is a colour too);
- a pip install that uv does not run, and pipx (uv tool installs and runs);
- a config file only those tools read.
"""

import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(Path(__file__).resolve().parent))
from change_base import change_base  # noqa: E402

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
    (("pipx",), re.compile(r"\bpipx[ \t]+(install|run)\b"), "runs pipx, not uv tool"),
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


def git(root: Path, *args: str) -> list[str]:
    out = subprocess.run(
        ["git", "-C", str(root), *args], capture_output=True, text=True, check=True
    ).stdout
    return [p for p in out.split("\0") if p]


def files(root: Path, base: str | None) -> list[str]:
    """Every tracked or new file, or with a base only those changed since it."""
    if base:
        listed = git(root, "diff", "-z", "--name-only", "--no-renames", base)
        listed += git(root, "ls-files", "-z", "--others", "--exclude-standard")
    else:
        listed = git(
            root, "ls-files", "-z", "--cached", "--others", "--exclude-standard"
        )
    return sorted({p for p in listed if p not in SKIPPED})


def base_of(root: Path, argv: list[str]) -> str | None:
    if "--all" in argv:
        return None
    if "--base" in argv:
        return argv[argv.index("--base") + 1]
    has_commit = subprocess.run(
        ["git", "-C", str(root), "rev-parse", "-q", "--verify", "HEAD"],
        capture_output=True,
    )
    return change_base(root) if has_commit.returncode == 0 else None


def findings(root: Path, base: str | None = None) -> list[str]:
    found = []
    for path in files(root, base):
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
    named = [
        a
        for i, a in enumerate(argv)
        if not a.startswith("--") and (i == 0 or argv[i - 1] != "--base")
    ]
    root = Path(named[0]) if named else ROOT
    found = findings(root, base_of(root, argv))
    for line in found:
        print(line)
    return 1 if found else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
