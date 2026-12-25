#!/usr/bin/env -S uv run --quiet --script
# /// script
# requires-python = ">=3.14"
# dependencies = []
# ///
"""What the required checks and the release job really run: `tool/checks_reach.py [root]`.

A mistake in such a file can make a check green that should be red, for every change beside
it, so a change to one is never joined with others (tool/protected.py, `ALONE`).
test_checks_reach.py holds that list to what this finds.

It starts from the workflows that run a required check or put a release live, and follows,
file by file: a `just` recipe to its text and the recipes it needs; a script to each script
it names, imports or loads by its path. Comments and docstrings do not count. A script in a
folder of its own (`frontend/tool/web_smoke/`) brings the whole folder: such folders are run
by pattern. So is each script the backend's and the app's own tests import or run. The
guardrail tests are not followed: they judge the tools, and no other change.
"""

import ast
import json
import re
import subprocess
import sys
from collections.abc import Iterator
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import github_checks
import tool_imports

ROOT = Path(__file__).resolve().parents[1]
RELEASES = ".github/workflows/deployed-check.yml"
# what merges, and what Vercel builds the app with (set on its site): no workflow names these
STARTS = (
    "tool/release.py",
    "tool/revert_release.py",
    "frontend/tool/vercel_build.sh",
)
BUILDS = ("backend/vercel.json", "frontend/vercel.json")
TESTS = re.compile(r"^\.claude/(guardrails/tests/|hooks/test_)")
SIDES = {"": "", "backend": "backend_just", "frontend": "frontend_just"}
# a script's folder: files directly in one stand alone, a folder inside one is one thing
SCRIPTS = re.compile(r"^(?:(?:backend/|frontend/)?tool|\.claude(?:/\w+)*?)/")
RUNS_JUST = re.compile(r"(?<![\w-])just\s+(?:--\S+\s+)*([a-z_][\w-]*)")
PATH = re.compile(r"[\w./-]*\w\.(?:py|sh|js|cjs|mjs|dart)\b")
# a string that is a command: not a sentence that names one, nor an indented line of help
COMMAND = re.compile(
    r"^((just|uv|env|bash|sh|python3?|node|dart)\s|\.{1,2}/\S"
    r"|([\w-]+/)*tool/\S+\.\w+(\s+(-|\S+$)|$))"
)

# the tests that judge the game, and the scripts they only try out: those judge nothing
JUDGES = re.compile(
    r"^(backend/tests/.*\.py|frontend/(test|test_\w+|integration_test)/.*\.dart)$"
)
ONLY_TRIED = {"tool/field_report.py"}
# (who, the script it names): named, never run, and why. One that is run must not be here.
ONLY_NAMED = {
    ("tool/gen_docs.py", "tool/handover_pictures.py"): "reads its sizes for a document",
    ("tool/drawn_from.py", "*"): "lists what a picture is made of",
}


def tracked(root: Path) -> list[str]:
    done = subprocess.run(
        ["git", "-C", str(root), "ls-files", "-co", "--exclude-standard"],
        capture_output=True,
        text=True,
        check=True,
    )
    return done.stdout.splitlines()


def workflows(root: Path) -> list[str]:
    """The workflows that hold a required check, and the one that puts a release live."""
    names = set(github_checks.required_names(root))
    found = [RELEASES]
    for path in sorted((root / ".github/workflows").glob("*.yml")):
        jobs = github_checks.jobs_of(path.read_text())
        titles = {github_checks.job_name(job) for job in jobs.values()}
        if any(
            re.fullmatch(re.sub(r"\\\$\\\{\\\{.*?\\\}\\\}", ".+", re.escape(t)), name)
            for t in titles
            if t
            for name in names
        ):
            found.append(path.relative_to(root).as_posix())
    return sorted(set(found))


def recipes(root: Path) -> dict[tuple[str, str], tuple[str, list[str]]]:
    """{(side, recipe): (its text, the recipes it needs)} of the three justfiles."""
    found = {}
    for side in SIDES:
        file = root / side / "justfile"
        done = subprocess.run(
            ["just", "--justfile", str(file), "--dump", "--dump-format", "json"],
            capture_output=True,
            text=True,
            check=True,
        )
        dump = json.loads(done.stdout)
        # a value set at the top may hold the script a recipe runs
        values = {n: json.dumps(a["value"]) for n, a in dump["assignments"].items()}
        for name, recipe in dump["recipes"].items():
            text = json.dumps(recipe["body"]) + json.dumps(recipe["parameters"])
            lines = [_line(line) for line in recipe["body"]]
            used = [v for n, v in values.items() if f'"{n}"' in text]
            needs = [d["recipe"] for d in recipe["dependencies"]]
            found[side, name] = ("\n".join([*lines, *used]), needs)
    return found


def _line(parts: list) -> str:
    """A recipe's line, its {{...}} parts as the words in them."""
    out = []
    for part in parts:
        if isinstance(part, str):
            out.append(part)
        else:
            out.append(" ".join(_words(part)))
    return "".join(out)


def _words(value: object) -> Iterator[str]:
    if isinstance(value, str):
        yield value
    elif isinstance(value, list):
        for one in value:
            yield from _words(one)


def words_of(path: Path) -> str:
    """What a file runs, as text: without comments; of a Python file only the strings that are
    a command, a path or a list of words (a message may name any tool: it runs none)."""
    text = path.read_text(errors="replace")
    if path.suffix != ".py":
        mark = r"//" if path.suffix in (".js", ".cjs", ".mjs", ".dart") else "#"
        text = re.sub(rf"(?m)(^|\s){mark}.*$", "", text)
        return re.sub(r"\$\{?\w+\}?/", "/", text)  # "$root/tool/x.py"
    tree = ast.parse(text)
    said = {
        id(node.body[0].value)
        for node in ast.walk(tree)
        if isinstance(
            node, (ast.Module, ast.FunctionDef, ast.AsyncFunctionDef, ast.ClassDef)
        )
        and node.body
        and isinstance(node.body[0], ast.Expr)
    }
    out = []
    for node in ast.walk(tree):
        if isinstance(node, (ast.List, ast.Tuple)):  # ["just", "check"]
            parts = [e.value if isinstance(e, ast.Constant) else "" for e in node.elts]
            if parts[:1] == ["just"]:
                out.append(" ".join(map(str, parts)))
        if (
            isinstance(node, ast.Constant)
            and isinstance(node.value, str)
            and id(node) not in said
            and (
                node.value == "tool"
                or COMMAND.match(node.value)
                or PATH.fullmatch(node.value.strip())
            )
        ):
            out.append(node.value)
    return "\n".join(out)


def imports_of(root: Path, path: Path, *more: Path) -> list[str]:
    tree = ast.parse(path.read_text())
    dirs = [*tool_imports.search_path(path, tree)[0], *more]
    by_path = "by_path" in path.read_text() or "importlib" in path.read_text()
    names, loaded = [], []
    for node in ast.walk(tree):
        if isinstance(node, ast.Import):
            names += [a.name for a in node.names]
        elif isinstance(node, ast.ImportFrom) and node.module and not node.level:
            names += [node.module, *(f"{node.module}.{a.name}" for a in node.names)]
        elif by_path and isinstance(node, ast.Call) and node.args:
            first = node.args[0]  # load("deployed_deep"), whatever the file calls it
            if isinstance(first, ast.Constant) and isinstance(first.value, str):
                loaded += [
                    d / f"{first.value}.py" for d in (path.parent, root / "tool")
                ]
    found = [p.relative_to(root).as_posix() for p in loaded if p.is_file()]
    for name in names:
        at = tool_imports.find(name, dirs)
        if at and at.resolve().is_relative_to(root.resolve()):
            found.append(at.resolve().relative_to(root.resolve()).as_posix())
    return found


def reached(root: Path = ROOT) -> dict[str, str]:
    """{file: what runs it} for every script the required checks and the release job run."""
    root = root.resolve()
    files = tracked(root)
    scripts = [f for f in files if SCRIPTS.match(f) and not TESTS.match(f) and "." in f]
    book = recipes(root)
    found: dict[str, str] = {}
    waiting: list[tuple[str, str, str]] = []  # (text, its side, who holds it)
    seen: set[tuple[str, str]] = set()

    def named(name: str, side: str, who: str) -> list[str]:
        """The scripts a path in a text means: from the root, from its side, beside the one
        who names it, or (a bare name, `ROOT / "tool" / "x.py"`) any of that name."""
        name = re.sub(r"^(\.{0,2}/)+", "", name)
        here = who.rsplit("/", 1)[0] if "/" in who else side
        for start in ("", f"{side}/", f"{here}/"):
            if start + name in scripts:
                return [start + name]
        if name == "__init__.py":
            return []
        return [s for s in scripts if s.endswith("/" + name)]

    def recipe(side: str, name: str, why: str) -> None:
        for at in dict.fromkeys((side, "", "frontend", "backend")):
            if (at, name) in book:
                break
        else:
            return
        if (at, name) in seen:
            return
        seen.add((at, name))
        text, needs = book[at, name]
        waiting.append((text, at, f"just {name}"))
        for need in needs:
            recipe(at, need, f"just {name}")

    def script(file: str, why: str) -> None:
        if file in found:
            return
        found[file] = why
        path = root / file
        inside = SCRIPTS.sub("", file)
        if "/" in inside:
            folder = file[: -len(inside)] + inside.split("/")[0] + "/"
            for other in scripts:
                if other.startswith(folder):
                    script(other, file)
        side = file.split("/")[0] if file.startswith(("backend/", "frontend/")) else ""
        if path.suffix in (".py", ".sh", ".js", ".cjs", ".mjs", ".dart"):
            waiting.append((words_of(path), side, file))
        if path.suffix == ".py":
            for other in imports_of(root, path):
                if other in scripts:
                    script(other, file)

    actions = [f for f in files if re.match(r"\.github/actions/.*\.ya?ml$", f)]
    for name in [*workflows(root), *actions]:
        waiting.append((words_of(root / name), "", name))
    for name in BUILDS:
        if (root / name).is_file():
            side = name.split("/")[0]
            waiting.append(((root / name).read_text(), side, name))
    for name in STARTS:
        if name in scripts:
            script(name, "outside the workflows")
    stems = "|".join(re.escape(Path(s).stem) for s in scripts if s.endswith(".py"))
    names_one = re.compile(rf"\btool\b|^\s*(import|from)\s+({stems})\b", re.M)
    for name in filter(JUDGES.match, files):
        path, side = root / name, name.split("/")[0]
        if not names_one.search(path.read_text()):
            continue
        text, used = words_of(path), []
        for m in PATH.finditer(text):
            if "tool/" in m[0]:
                used += named(m[0], side, name)
            elif re.search(r"(?m)^tool$", text):  # ROOT / "tool" / "x.py"
                used.append(f"tool/{m[0]}")
        if (
            path.suffix == ".py"
        ):  # pytest has tool/ on its path (backend/pyproject.toml)
            used += imports_of(root, path, root / "tool")
        for file in used:
            if file in scripts and file not in ONLY_TRIED:
                script(file, name)
    while waiting:
        text, side, who = waiting.pop()
        for m in RUNS_JUST.finditer(text):
            recipe(side, m[1], who)
        for at, called in SIDES.items():
            for m in re.finditer(rf"{called}\W+([a-z_][\w-]*)", text) if called else ():
                recipe(at, m[1], who)
        for m in PATH.finditer(text):
            for file in named(m[0], side, who):
                if (who, file) in ONLY_NAMED or (who, "*") in ONLY_NAMED:
                    continue
                script(file, who)
    return found


def main(argv: list[str]) -> int:
    root = Path(argv[0]) if argv else ROOT
    for file, why in sorted(reached(root).items()):
        print(f"{file}  <- {why}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
