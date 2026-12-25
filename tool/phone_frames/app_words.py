"""The app's own words for the bench, by copy key, from the frontend it measures.

script.py finds each control and waits for each answer by the words a player reads. It
names them by copy key (`say("VoteCopy.voteFor", name="Bea")`), never by the words, so
a control reworded in frontend/lib/design_system/copy/ is looked for in its new words
with no edit to the bench. The words are those of the frontend being measured:
`PHONE_FRAMES_FRONTEND` (run.sh passes the one it builds; speed_verdict.py and
base_film.py set it to each side's checkout), else this tree's. The Dart is read by
copy_page.py's parser, the one that makes the copy page.

- `say(key, **values)`: the words; a template with its gaps filled, or, with no values,
  its words before the first gap (a prefix: "Vote for "). `Class.key[i]`: a list's item.
- `starts(key, **values)`: a pattern for a control whose label begins with the words;
  `whole(...)`: one whose label is them.
- `worded(*keys)`: the first of the keys that frontend's copy has (the last if none), for
  a control an older build, measured beside this one, does not have yet.
- `check(frontend)`: every key the bench names (the first argument of say/starts/whole,
  written as a string in tool/phone_frames/), with the gaps it fills, is in that
  frontend's copy; else one line each: where the bench names it, the key, the copy file.
  run.sh runs it before it starts anything.
- `keys_only()`: the words are the keys themselves, read from no file. The moments are
  walked so without a browser (script.names, the tests): no copy change can fail them.

usage: app_words.py [<frontend>]   (the check; default: the frontend measured)
"""

import ast
import contextlib
import os
import re
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path.insert(0, str(HERE.parent))
import copy_page  # noqa: E402

COPY = Path("lib") / "design_system" / "copy"
KEY = re.compile(r"([A-Z]\w*)\.(\w+)(?:\[(\d+)\])?\Z")
GAP = re.compile(r"\{(\w+)\}")
NAMED_BY = ("say", "starts", "whole")
_KEYS_ONLY = []
_READ = {}


class Unworded(LookupError):
    """A key the bench names that the frontend's copy does not have as words."""


def measured():
    return Path(os.environ.get("PHONE_FRAMES_FRONTEND") or ROOT / "frontend")


def _unescape(match):
    text = match.group(1) if match.group(1) is not None else match.group(2)
    return re.sub(r"\\(.)", lambda m: {"n": "\n", "t": "\t"}.get(m[1], m[1]), text)


class _Words:
    def said(self, key, values):
        raise NotImplementedError

    def say(self, key, **values):
        return self.said(key, values)[0]

    def starts(self, key, **values):
        return "^" + re.escape(self.say(key, **values))

    def whole(self, key, **values):
        words, filled = self.said(key, values)
        if not filled:
            raise Unworded(f"{key} has gaps: give their values for its whole words")
        return "^" + re.escape(words) + "$"


class Keys(_Words):
    """The keys in place of the words, with the values given."""

    def said(self, key, values):
        given = ", ".join(f"{k}={v}" for k, v in sorted(values.items()))
        return (f"{key}({given})" if values else key), True


class Copy(_Words):
    """The words of one frontend's copy files."""

    def __init__(self, frontend):
        self.folder = Path(frontend) / COPY
        self.files, self.members = {}, {}
        for path in sorted(self.folder.glob("*.dart")):
            for item in copy_page.parse(path):
                self.files[item["name"]] = path
                for member in item["members"]:
                    self.members[item["name"], member["name"]] = member

    def where(self, name):
        return self.files.get(name, self.folder)

    def text(self, key, seen=()):
        found = KEY.match(key)
        if not found:
            raise Unworded(f"{key} is not a copy key (Class.key, or Class.key[i])")
        name, field, item = found.groups()
        member = self.members.get((name, field))
        if member is None:
            what = "" if name in self.files else f" (no class {name})"
            raise Unworded(f"{key} is not in {self.where(name)}{what}")
        value = member.get("value", "").strip()
        strings = [_unescape(m) for m in copy_page.STRING.finditer(value)]
        other = member["same_as"]
        if not strings and re.fullmatch(r"\w+(\.\w+)?", other) and key not in seen:
            other = other if "." in other else f"{name}.{other}"
            return self.text(other + (f"[{item}]" if item else ""), (*seen, key))
        listed = value.startswith("[")
        if item is not None and listed and int(item) < len(strings):
            return strings[int(item)]
        if item is not None or listed or not strings:
            raise Unworded(f"{key} in {self.where(name)} is not one line of words")
        return "".join(strings)

    def said(self, key, values):
        text = self.text(key)
        gaps = GAP.findall(text)
        where = self.where(key.split(".")[0])
        if values:
            if set(values) != set(gaps):
                raise Unworded(
                    f"{key} in {where} fills {{{'}, {'.join(gaps)}}}, given"
                    f" {', '.join(sorted(values))}"
                )
            return GAP.sub(lambda m: str(values[m[1]]), text), True
        if not gaps:
            return text, True
        before = GAP.split(text, maxsplit=1)[0]
        if not before:
            raise Unworded(
                f"{key} in {where} begins with {{{gaps[0]}}}: give its values"
            )
        return before, False


def words():
    if _KEYS_ONLY:
        return Keys()
    frontend = measured()
    if frontend not in _READ:
        _READ[frontend] = Copy(frontend)
    return _READ[frontend]


def say(key, **values):
    return words().say(key, **values)


def starts(key, **values):
    return words().starts(key, **values)


def whole(key, **values):
    return words().whole(key, **values)


def worded(*keys):
    for key in keys[:-1]:
        with contextlib.suppress(Unworded):
            say(key)
            return key
    return keys[-1]


def ready_shows(table):
    """04 and 08 once this phone alone is ready: a check and the count."""
    return [say("CommonCopy.readyDone"), say("CommonCopy.progress", d=1, n=table.seats)]


@contextlib.contextmanager
def keys_only():
    _KEYS_ONLY.append(True)
    try:
        yield
    finally:
        _KEYS_ONLY.pop()


def named(path):
    """(line, how, key, the gaps it fills) for each key `path` names."""
    for node in ast.walk(ast.parse(path.read_text())):
        if not isinstance(node, ast.Call) or not node.args:
            continue
        how = getattr(node.func, "id", None) or getattr(node.func, "attr", None)
        key = node.args[0]
        if how in NAMED_BY and isinstance(key, ast.Constant):
            gaps = {k.arg for k in node.keywords if k.arg}
            yield node.lineno, how, key.value, gaps


def check(frontend, files=None):
    """One line for each key the bench names that `frontend`'s copy cannot give."""
    copy = Copy(frontend)
    if not copy.files:
        return [f"{copy.folder}: no copy files there, so no words to look for"]
    problems = {}
    for path in files or sorted(HERE.glob("*.py")):
        shown = path.relative_to(ROOT) if path.is_relative_to(ROOT) else path
        for line, how, key, gaps in sorted(named(path)):
            try:
                getattr(copy, how)(key, **dict.fromkeys(gaps, "x"))
            except Unworded as e:
                problems.setdefault(str(e), f"{shown}:{line}: {e}")
    return list(problems.values())


def main(argv):
    frontend = Path(argv[0]) if argv else measured()
    problems = check(frontend)
    for problem in problems:
        print(f"[phone-frames] {problem}", file=sys.stderr)
    return 2 if problems else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
