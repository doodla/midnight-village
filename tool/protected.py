"""Which files decide what is checked, built and released, and so may not vouch for
themselves (tool/live_proof.py) nor for another change beside them (tool/train.py).

All of `PROTECTED`, but for two kinds that are like any other file, since every required
check still runs on exactly the files that go live, and a second round would run the same:

- `NAMED`: the set-up of the game's own tests and the app's libraries. They weigh on every
  test, so the pull request's description says why they change (tool/guard_edits.py);
- what `idle` finds: a tool that no required check and no release runs (filming, timing), or
  a known test of one (`IDLE_TESTS`). `ALONE` carries that:
  test_checks_reach.py holds it to what tool/checks_reach.py finds in the workflows, the
  recipes, the scripts and the game's own tests.
"""

import re
import sys

# What decides which checks run, how, and what is built and goes live.
PROTECTED = re.compile(
    r"^(\.github/|\.claude/|(backend/|frontend/)?tool/|docs/dev/main-ruleset\.json$"
    r"|(.*/)?(justfile|vercel\.json|pyproject\.toml|uv\.lock|conftest\.py"
    r"|(ruff|ty|uv)\.toml|dart_test\.yaml|analysis_options\.yaml|pubspec\.yaml|pubspec\.lock)$|backend/tests/tiers\.py$)"
)
NAMED = re.compile(
    r"^(backend/tests/([^/]+/)*conftest\.py|frontend/pubspec\.(yaml|lock))$"
)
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
tool/previous_build_check.sh tool/promote_live.py tool/protected.py tool/pub_flag.py tool/release.py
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
# What the hooks run: no required check, but a hook is held, so its script is too.
HOOKED = frozenset(
    """
tool/flutter_root.sh tool/handover_died.py tool/lead_mode.py tool/setup_env.sh tool/tidy.py
""".split()
)
# What tool/checks_reach.py can follow. Any other file in tool/ (a list, a setting) may be
# read by a check without a trace, so it stays protected.
SCRIPT = re.compile(r"^tool/.+\.(py|sh|js|cjs|mjs|dart)$")
# The guardrail tests known to judge only such tools (filming, holding), by name. Any other
# test there, a new one too, may judge a hook, a build or a check: it stays protected.
IDLE_TESTS = re.compile(
    r"^\.claude/guardrails/tests/test_(phone_(page|waits)|play_(exam|through_tables|verdict)"
    r"|speed_verdict|tap_hold_parts)\.py$"
)


def idle(name: str) -> bool:
    """A tool the checks and the release never run, or a known test of one. Not one
    named like a held script or a module of Python: Python would load tool/heavy/ in place
    of tool/heavy.py, and tool/json.py in place of its own."""
    if not SCRIPT.match(name):
        return bool(IDLE_TESTS.match(name))
    held = {re.split(r"[/.]", script)[1] for script in ALONE | HOOKED}
    return re.split(r"[/.]", name)[1] not in held | sys.stdlib_module_names


def protects(name: str) -> bool:
    """Whether this file may not vouch for itself or for a change beside it."""
    return bool(PROTECTED.match(name)) and not NAMED.match(name) and not idle(name)
