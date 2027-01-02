"""Which changes may be joined and checked once (tool/release.py), and who steps out when
the joined checks are red.

A group sends either players' changes or tools, never both:

- **ordinary**: no change touches what checks, builds or releases the game
  (tool/protected.py; a tool that none of these runs is ordinary too). It goes live on the
  joined checks.
- **tools**: some change does, and then none may send players anything. Main's own checks
  run before anything counts as checked, as for one such change alone.

**Alone, always:** a migration (the live database only goes forward), and `ALONE`: what the
required checks and the release really run. A mistake there can make a check green that
should be red, for every change beside it. test_checks_reach.py holds `ALONE` to what
tool/checks_reach.py finds in the workflows, the recipes and the scripts themselves.
"""

import re
from collections.abc import Callable

import promote_live
from live_proof import MIGRATION
from protected import ALONE, OWN_JUDGES, protects

# The rest of what is protected (.github/, justfiles, settings and lock files) is always alone too.
MAY_JOIN = re.compile(r"^(\.claude/|tool/)")
RED_FILE = re.compile(r"(?:[\w.-]+/)*(?:test_\w+\.py|\w+_test\.dart|[\w.]+\.test\.cjs)")
# How a red run names a test file: the guardrails' own line, or the list tool/failed_tests.py
# prints. GitHub puts a time before each line.
NAMES_RED = re.compile(r"^(?:\S+Z )?(?:FAILED |  (?=(?:test|tests|test_\w+)/\S+:\d+$))")


def why_alone(number: str, files: list[str]) -> str:
    """Why this change is never in a group; '' when it may be."""
    for name in files:
        if MIGRATION.match(name):
            return (
                f"#{number} has a migration ({name}). A migration goes alone, once live is"
                " level with main (docs/dev/deploy-vercel.md)"
            )
        if protects(name) and (
            name in ALONE or OWN_JUDGES.match(name) or not MAY_JOIN.match(name)
        ):
            return f"#{number} changes what checks, builds or releases the game ({name}): it goes alone"
    if (name := tool_in(files)) and (what := sent(files)):
        return (
            f"#{number} changes a tool ({name}) and sends players something ({what}):"
            " it goes alone"
        )
    return ""


def tool_in(files: list[str]) -> str:
    """The first file that makes a change a tools change; '' when it is an ordinary one."""
    return next((name for name in files if protects(name)), "")


def sent(files: list[str]) -> str:
    """The first file that reaches players; '' when none does."""
    for _, folder, not_shipped in promote_live.SIDES.values():
        for name in files:
            if promote_live.ships(name, folder, not_shipped):
                return name
    return ""


def not_together(files_of: dict[str, list[str]]) -> str:
    """Why these changes may not share a group; '' when they may."""
    tools = {n: name for n, files in files_of.items() if (name := tool_in(files))}
    players = {n: name for n, files in files_of.items() if (name := sent(files))}
    if not tools or not players:
        return ""
    (tool, name), (player, what) = (
        next(iter(tools.items())),
        next(iter(players.items())),
    )
    return (
        f"#{tool} changes a tool ({name}) and #{player} sends players something ({what}):"
        " tools go together, and players' changes go together, never both in one group"
    )


def red_files(log: str) -> list[str]:
    """The test files a red job's log says failed, each once."""
    named = []
    for line in log.splitlines():
        if NAMES_RED.match(line):
            named += RED_FILE.findall(line)
    return list(dict.fromkeys(named))


def uses(text: str, name: str) -> bool:
    """Whether a test imports `name`, loads it or gives its path. A bare word is no sign:
    half the tests hold "status" or "run"."""
    inside = re.sub(r"^(backend|frontend/lib|frontend|tool)/", "", name)
    if "/" in inside and inside in text:
        return True
    if not name.endswith(".py"):
        return f"tool/{inside}" in text
    dotted = re.escape(inside.removesuffix(".py").replace("/", "."))
    return bool(
        re.search(rf"(?m)^\s*(import|from) {dotted}\b|[\"'/]{dotted}(\.py)?[\"']", text)
    )


def named_in(words: str, files_of: dict[str, list[str]]) -> dict[str, str]:
    """{change: a file of its that these words name}, also as a check that runs inside
    backend/ or frontend/ names it."""

    def named(name: str) -> bool:
        inside = re.escape(re.sub(r"^(backend|frontend)/", "", name))
        start = rf"(?<![\w./-])({re.escape(name.split('/')[0])}/)?"
        return bool(re.search(rf"{start}{inside}(?![\w/-]|\.\w)", words))

    return {
        number: name
        for number, files in files_of.items()
        for name in reversed(files)
        if named(name)
    }


def steps_out(
    numbers: list[str],
    files_of: dict[str, list[str]],
    red: list[str],
    text_of: Callable[[str], str],
) -> tuple[list[str], str]:
    """(who leaves the group, why). The one change that wrote a red test, or a file that
    test names; else the later half: each was green alone, so it is a clash between them or
    a test that wobbles, and half a group tells which half holds it."""
    guilty = {}
    for test in red:
        about = text_of(test)
        for number in numbers:
            for name in files_of[number]:
                if name.endswith(test) or uses(about, name):
                    guilty.setdefault(number, (test, name))
    if len(guilty) == 1:
        ((number, (test, name)),) = guilty.items()
        return [number], f"{test} is red, and #{number} changed {name}"
    said = "several of them touch it" if guilty else "none of them touches it"
    what = f"{', '.join(red[:3])} is red and {said}" if red else "no red test is named"
    return numbers[(len(numbers) + 1) // 2 :], f"{what}, so the later half steps out"
