#!/usr/bin/env -S uv run --quiet --script
# /// script
# requires-python = ">=3.14"
# dependencies = []
# ///
"""Which catalogue states a changed Dart file outside `frontend/lib/` can reach (a gallery
page, a fixture, a pump or judging helper), read from the code itself:

- The files are the ones the drawing loads (`frontend/test_screens/look_test.dart`, followed
  through imports, exports and parts: tool/drawn_from.py), read from the working tree.
- Each file is cut into its top-level declarations (a class, a function, a constant). A
  declaration mentions another when it holds that declaration's name (comments do not
  count; a string does, so a name used in an interpolation is never missed).
- A state starts from the declarations that made its entry: the catalogue records the
  `file:line` frames of the call that built each entry (`ScreenEntry.registeredAt`,
  frontend/test_screens/state_widgets_test.dart writes them to build/state_sources.json).
- A changed file reaches a state when one of its declarations is one of the state's own, or
  one the state's declarations mention, at any depth. A helper only judging code mentions
  (the sweep's rules, which no state's pump calls) therefore reaches no state.

Never narrower than the code allows: a name is matched wherever it is declared, a state
with no recorded frames is reached by every such change, and what cannot be read (a file
with no declaration or one whose name cannot be read, one the drawing loads for every state,
one that was removed) reaches
every state and is named.
"""

import posixpath
import re
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import drawn_from

FRONTEND = drawn_from.FRONTEND
LIB = f"{FRONTEND}/lib/"
IDENT = re.compile(r"[A-Za-z_]\w*")
CLASSLIKE = re.compile(
    r"^(?:(?:abstract|base|final|sealed|interface|mixin|macro)\s+)*"
    r"(class|mixin|enum|typedef|extension\s+type|extension)\s+(?!on\b)(\w+)"
)
DIRECTIVE = re.compile(r"(?:import|export|part|library)\b")
OPEN, CLOSE = "([{", ")]}"
NOT_A_NAME = frozenset(
    "Function final const var late static external abstract covariant void dynamic"
    " get set async sync return new this super".split()
)


def is_test_side(path: str) -> bool:
    """A Dart file of the frontend outside lib/: gallery pages, fixtures, helpers, tests."""
    return (
        path.startswith(f"{FRONTEND}/")
        and path.endswith(".dart")
        and not path.startswith(LIB)
    )


def blank(text: str) -> tuple[str, str]:
    """(text with comments and string contents blanked, text with only comments blanked),
    both as long as `text`, newlines kept. The first is for structure, the second for the
    names a declaration mentions."""
    n = len(text)
    plain, named = list(text), list(text)

    def hide(a: int, b: int, both: bool) -> None:
        for k in range(a, b):
            if text[k] != "\n":
                plain[k] = " "
                if both:
                    named[k] = " "

    def string(i: int) -> int:
        """`i` is at the opening quote or an `r` before it; the index after the string."""
        raw = text[i] == "r"
        i += raw
        quote = text[i]
        triple = text.startswith(quote * 3, i)
        i += 3 if triple else 1
        start = i
        while i < n:
            c = text[i]
            if c == "\\" and not raw:
                i += 2
            elif c == "$" and not raw and text.startswith("{", i + 1):
                hide(start, i, False)
                i = code(i + 2, True)
                start = i
            elif text.startswith(quote * 3, i) if triple else c == quote or (c == "\n"):
                break
            else:
                i += 1
        hide(start, i, False)
        return min(n, i + (3 if triple else 1))

    def code(i: int, braced: bool) -> int:
        depth = 0
        while i < n:
            c = text[i]
            if text.startswith("//", i):
                j = text.find("\n", i)
                j = n if j < 0 else j
                hide(i, j, True)
                i = j
            elif text.startswith("/*", i):
                j = text.find("*/", i + 2)
                j = n if j < 0 else j + 2
                hide(i, j, True)
                i = j
            elif c in "'\"" or (
                c == "r"
                and i + 1 < n
                and text[i + 1] in "'\""
                and not _word(text, i - 1)
            ):
                i = string(i)
            elif braced and c == "{":
                depth += 1
                i += 1
            elif braced and c == "}":
                if depth == 0:
                    return i + 1
                depth -= 1
                i += 1
            else:
                i += 1
        return n

    code(0, False)
    return "".join(plain), "".join(named)


def _word(text: str, i: int) -> bool:
    return i >= 0 and (text[i].isalnum() or text[i] == "_")


class Decl:
    def __init__(
        self,
        path: str,
        first: int,
        last: int,
        name,
        mentions: set[str],
        gives,
        text: str = "",
    ):
        self.path, self.first, self.last = path, first, last
        self.name, self.mentions, self.gives, self.text = name, mentions, gives, text


def top_level(plain: str) -> list[tuple[int, int]]:
    """The (start, end) offsets of each top-level declaration; directives are left out."""
    out, depth, start, header_has_equals = [], 0, None, False
    for i, c in enumerate(plain):
        if start is None:
            if c.isspace():
                continue
            start, depth, header_has_equals = i, 0, False
        if c in OPEN:
            depth += 1
        elif c in CLOSE:
            depth -= 1
            if depth == 0 and c == "}" and not header_has_equals:
                out.append((start, i + 1))
                start = None
        elif c == ";" and depth == 0:
            out.append((start, i + 1))
            start = None
        elif c == "=" and depth == 0:
            header_has_equals = True
    if start is not None and plain[start:].strip():
        out.append((start, len(plain)))
    return [(a, b) for a, b in out if not DIRECTIVE.match(plain[a:b])]


def shallow(piece: str) -> str:
    """`piece` with what lies inside any bracket dropped (the brackets stay)."""
    out, depth = [], 0
    for c in piece:
        if c in OPEN:
            if depth == 0:
                out.append(c)
            depth += 1
        elif c in CLOSE:
            depth -= 1
            if depth == 0:
                out.append(c)
        elif depth == 0:
            out.append(c)
    return "".join(out)


def unangled(text: str) -> str:
    """The text without its generic arguments (`Map<String, int>` becomes `Map`)."""
    while True:
        smaller = re.sub(r"<[^<>]*>", "", text)
        if smaller == text:
            return text
        text = smaller


def typeless(text: str) -> str:
    """The text without the types written with brackets: a function type
    (`Function(Object)`, shallowed to `Function()`) and a record type (`(int, int)`
    before a name), so the first bracket left is the declaration's own."""
    text = re.sub(r"\bFunction\s*\(\)\??", " ", text)
    return re.sub(r"(?<![\w$])\(\)\??(?=\s*[A-Za-z_])", " ", text)


def names_of(piece: str) -> tuple[str | None, set[str]]:
    """(the name a declaration is known by, every name it gives): a class its own name;
    an extension everything in it, since its members are called through other names."""
    top = shallow(piece)
    top = re.sub(r"@[\w.]+(\(\))?\s*", "", top).strip()
    found = CLASSLIKE.match(top)
    if found:
        name = found.group(2)
        gives = {name}
        if found.group(1).startswith(("extension", "mixin")):
            gives |= set(IDENT.findall(piece))
        return name, gives
    if top.startswith("extension"):
        return None, set(IDENT.findall(piece))
    flat = typeless(unangled(top))
    ends = re.search(r"[({=;]", flat)
    head = flat[: ends.start()] if ends else flat
    words = IDENT.findall(head)
    name = words[-1] if words and words[-1] not in NOT_A_NAME else None
    gives = {name} if name else set()
    if ends and ends.group() == "=":
        for segment in flat.split(",")[1:]:
            words = IDENT.findall(segment.split("=")[0])
            if words:
                gives.add(words[0])
    return name, gives


def judged_spans(plain: str, fields: set[str]) -> list[tuple[int, int]]:
    """The spans of `plain` that only set or declare one of `fields`: a named argument or
    default (`sweep: expr`, `this.sweep = expr`) up to the end of its expression, and a
    field declaration (`final T sweep;`)."""
    spans = []
    for field in sorted(fields):
        word = re.escape(field)
        for found in re.finditer(rf"(?<![\w.])(?:this\.)?{word}\b\s*(:|=(?!=))", plain):
            spans.append((found.start(), expression_end(plain, found.end())))
        for found in re.finditer(rf"\bfinal\b[^;{{}}]*?\b{word}\s*;", plain):
            spans.append((found.start(), found.end()))
    return spans


def expression_end(plain: str, i: int) -> int:
    depth = 0
    while i < len(plain):
        c = plain[i]
        if c in OPEN:
            depth += 1
        elif c in CLOSE:
            depth -= 1
            if depth < 0:
                return i
        elif c in ",;" and depth == 0:
            return i
        i += 1
    return i


def parse(path: str, text: str, judged: frozenset[str] = frozenset()) -> list[Decl]:
    """The declarations of one file; `judged` are entry fields only judging code reads,
    whose values (`sweep: ...`) are not part of what the declaration draws."""
    plain, named = blank(text)
    starts = [0] + [i + 1 for i, c in enumerate(text) if c == "\n"]

    def line(offset: int) -> int:
        low, high = 0, len(starts)
        while high - low > 1:
            mid = (low + high) // 2
            if starts[mid] <= offset:
                low = mid
            else:
                high = mid
        return low + 1

    out = []
    for a, b in top_level(plain):
        name, gives = names_of(plain[a:b])
        seen = list(named[a:b])
        for x, y in judged_spans(plain[a:b], set(judged)):
            for k in range(x, y):
                seen[k] = " "
        out.append(
            Decl(
                path,
                line(a),
                line(b - 1),
                name,
                set(IDENT.findall("".join(seen))),
                gives,
                plain[a:b],
            )
        )
    return out


def library(path: str, text: str) -> str:
    """The file a private name belongs to: a part's own library is the file it is part of."""
    found = re.search(r"^part\s+of\s+['\"]([^'\"]+)['\"]", text, re.M)
    if not found:
        return path
    return posixpath.normpath(posixpath.join(posixpath.dirname(path), found.group(1)))


def closure(root: Path, entries=drawn_from.ENTRIES) -> set[str]:
    """The Dart files `entries` load, from the working tree (drawn_from.closure reads a
    commit)."""
    pubspec = root / FRONTEND / "pubspec.yaml"
    package = drawn_from.package_name(pubspec.read_text() if pubspec.is_file() else "")
    seen = {e for e in entries if (root / e).is_file()}
    frontier = sorted(seen)
    while frontier:
        following = []
        for path in frontier:
            text = (root / path).read_text(errors="replace")
            for target in drawn_from.targets(path, text, package):
                if target not in seen and (root / target).is_file():
                    seen.add(target)
                    following.append(target)
        frontier = following
    return seen


def where(frames: list[str], root: Path) -> list[tuple[str, int]]:
    """(file relative to `root`, line) for each `path:line` frame the catalogue recorded."""
    found = []
    for frame in frames:
        name, _, number = frame.rpartition(":")
        if not number.isdigit():
            continue
        path = Path(name)
        if path.is_absolute():
            try:
                path = path.relative_to(root)
            except ValueError:
                _, mark, rest = name.partition(f"/{FRONTEND}/")
                path = Path(FRONTEND, rest) if mark else path
        found.append((str(path), int(number)))
    return found


def judging_only(
    root: Path,
    parsed: dict[str, list[Decl]],
    states: list[str],
    sources: dict[str, list[str]],
) -> frozenset[str]:
    """The fields of the class every state's entry is built by that no code the drawing
    loads reads (`sweep`: only the screen sweep does, and it is not loaded by the
    drawing). What a state passes for one is not part of what it draws."""
    firsts: dict[int, list[Decl]] = {}
    count = 0
    for state in states:
        spots = where(sources.get(state) or [], root)
        if not spots:
            continue
        count += 1
        path, number = spots[0]
        for d in parsed.get(path, ()):
            if d.first <= number <= d.last:
                firsts.setdefault(id(d), []).append(d)
    hubs = [v[0] for v in firsts.values() if len(v) == count]
    if len(hubs) != 1:
        return frozenset()
    hub = hubs[0]
    fields = set(re.findall(r"\bthis\.(\w+)", hub.text))
    own = hub.text
    for a, b in sorted(judged_spans(own, fields), reverse=True):
        own = own[:a] + " " * (b - a) + own[b:]
    others = "\n".join(d.text for ds in parsed.values() for d in ds if d is not hub)
    return frozenset(
        f
        for f in fields
        if not re.search(rf"(?<!this)\.{re.escape(f)}\b", others)
        and not re.search(rf"\b{re.escape(f)}\b", own)
    )


def reach(
    root: Path,
    changed: list[str],
    states: list[str],
    sources: dict[str, list[str]],
) -> tuple[set[str] | None, str]:
    """(the states these changed test-side files can reach, or None for every state; why
    when it is none or every one)."""
    files = closure(root)
    always = closure(root, ("frontend/test_screens/flutter_test_config.dart",))
    texts = {
        name: (root / name).read_text(errors="replace")
        for name in sorted(files)
        if not name.startswith(LIB)
    }
    parsed = {name: parse(name, text) for name, text in texts.items()}
    judged = judging_only(root, parsed, states, sources)
    if judged:
        parsed = {name: parse(name, text, judged) for name, text in texts.items()}
    owner = {name: library(name, text) for name, text in texts.items()}
    seeds: list[Decl] = []
    for name in changed:
        if name.startswith(LIB):
            continue
        if name in always or name in drawn_from.ENTRIES:
            return (
                None,
                f"{name} is loaded by every drawing, so it can change any state",
            )
        if name not in files:
            if (root / name).is_file():
                continue
            return None, f"{name} was removed: it can change any state"
        if not parsed[name]:
            return None, (
                f"{name} declares nothing a state's code can name (a file of"
                " imports or exports), so it can change any state"
            )
        for decl in parsed[name]:
            if not decl.gives:
                return None, (
                    f"{name}:{decl.first}: cannot read this declaration's name,"
                    " so it reaches every state"
                )
        seeds += parsed[name]
    if not seeds:
        return set(), (
            f"{', '.join(changed)}: the drawing does not load it, so no state draws it"
        )
    every = [d for decls in parsed.values() for d in decls]

    def key(decl: Decl, name: str) -> tuple[str, str]:
        return (owner[decl.path] if name.startswith("_") else "", name)

    giving: dict[tuple[str, str], list[int]] = {}
    for index, decl in enumerate(every):
        for name in decl.gives:
            giving.setdefault(key(decl, name), []).append(index)
    users: dict[int, set[int]] = {}
    for index, decl in enumerate(every):
        for name in decl.mentions:
            for other in giving.get(key(decl, name), ()):
                users.setdefault(other, set()).add(index)
    place = {id(d): i for i, d in enumerate(every)}
    reached = {place[id(d)] for d in seeds}
    frontier = list(reached)
    while frontier:
        following = []
        for index in frontier:
            for user in users.get(index, ()):
                if user not in reached:
                    reached.add(user)
                    following.append(user)
        frontier = following
    starts: dict[str, set[int]] = {}
    for state in states:
        spots = where(sources.get(state) or [], root)
        mine = {
            place[id(d)]
            for path, number in spots
            for d in parsed.get(path, ())
            if d.first <= number <= d.last
        }
        if not mine and spots:
            mine = {place[id(d)] for path, _ in spots for d in parsed.get(path, ())}
        starts[state] = mine
    # a declaration every state starts from is the catalogue's assembly, nobody's entry
    shared = set.intersection(*[m for m in starts.values() if m] or [set()])
    found: set[str] = set()
    for state, mine in starts.items():
        own = mine - shared if len(starts) > 1 and mine - shared else mine
        if not own or own & reached:
            found.add(state)
    if found:
        return found, ""
    names = {Path(changed_name).name for changed_name in changed}
    near = sorted(
        {
            every[i].path
            for i in reached
            if every[i].path not in changed and every[i].path in parsed
        }
    )
    users_said = ", ".join(f"`{n}`" for n in near[:4]) or "nothing"
    return set(), (
        f"{', '.join(sorted(names))} reaches no catalogue state: no state's entry"
        f" calls what it declares (only {users_said} use it, and they are not part of"
        " any state's pump)"
    )
