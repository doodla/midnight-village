"""Which changes may be joined and checked once (tool/release.py), and who steps out when
the joined checks are red.

A group sends either players' changes or tools, never both:

- **ordinary**: no change touches what checks, builds or releases the game (`PROTECTED`,
  tool/live_proof.py). It goes live on the joined checks.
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
from live_proof import MIGRATION, PROTECTED

# The rest of PROTECTED (.github/, justfiles, settings and lock files) is always alone too.
MAY_JOIN = re.compile(r"^(\.claude/|tool/)")
ALONE = frozenset(
    """
tool/app_tests.py tool/astral_only.py tool/brief.py tool/brief_areas.py tool/brief_docs.py
tool/brief_names.py tool/by_path.py tool/change_base.py tool/check_file_sizes.py
tool/check_instruction_links.py tool/check_instruction_links.sh tool/checks_reach.py tool/clashes.py
tool/commit_msg.py
tool/context_budget.py tool/copy_page.py tool/deployed_check.py tool/deployed_deep.py
tool/deployed_drawing_thread.py tool/deployed_sockets.py tool/deployed_timing.py
tool/doc_lines.py tool/drawn_from.py tool/ensure_env.sh tool/failed_tests.py tool/foreground.py
tool/gen_docs.py tool/github_checks.py tool/guard_edits.py tool/guardrail_run.py
tool/handover_file.py tool/handover_github.py tool/heavy.py
tool/heavy_uses.py tool/job_ask.py tool/job_log.py tool/job_run.py tool/jobs.py tool/live_builds.py tool/live_due.py tool/live_proof.py
tool/main_red.py tool/main_round.py
tool/owner_words.py tool/path_without.py tool/piece_kept.py tool/piece_screens.py
tool/previous_build_check.sh tool/promote_live.py tool/pub_flag.py tool/release.py
tool/release_note.py tool/repo_files.py tool/revert_release.py tool/root_recipes.py tool/skills.py
tool/state_reach.py tool/test_parts.py tool/test_times.py tool/tool_imports.py tool/train.py
tool/words_added.py
""".split()
)
# What judges this tool itself: weakened beside others, nobody would look at it.
OWN_JUDGES = re.compile(
    r"^\.claude/guardrails/tests/(release_repo|test_(checks_reach|train|release\w*|live_\w+"
    r"|short_way|promote_live|revert_release|merge_rules|workflows|github_checks))\.py$"
)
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
        if PROTECTED.match(name) and (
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
    return next((name for name in files if PROTECTED.match(name)), "")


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
