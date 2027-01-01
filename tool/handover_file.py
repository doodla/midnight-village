"""The hand-over file (tool/handover.py), written from one tip's state (tool/handover_run.py)
each time a step starts or ends, in one fixed shape.

Its first line is one of four, and only one says READY:
- **READY**: every step passed on exactly the files of the tip the file names (nothing
  edited, nothing untracked but what .gitignore names), and every reached state was drawn.
- **FAILED**: a step failed; its name and first failing line follow.
- **STILL RUNNING, NOT READY**: steps are running or have not started; it says which.
- **STOPPED, NOT READY**: not every step ran on the tip's files (the worktree differed, or
  the run ended first), or its pull request is a draft, and why.
"""

import sys
import tempfile
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import by_path
from job_run import whole

ROOT = Path(__file__).resolve().parents[1]
SPEC_FOR = ("frontend/lib/features/", "frontend/lib/design_system/copy/")

PASSED, FAILED, RUNNING, WAITING, SKIPPED = (
    "passed",
    "FAILED",
    "running",
    "not yet started",
    "not run: an earlier step failed",
)
PICTURES = (
    "the reached states drawn beside main at 412x915 and 360x640 (contact sheets)"
)


# Who answered a step this machine did not run (tool/handover_github.py).
GITHUB = "GitHub"

# How a step was kept that `just piece-check` passed (tool/handover_run.py's steps_state).
IN_PIECE_CHECK = "piece-check"


def tool(name: str):
    module = by_path.load(ROOT / "tool" / f"{name}.py")
    module.ROOT = ROOT
    return module


def git(*args: str) -> str:
    import subprocess

    return subprocess.run(
        ["git", "-C", str(ROOT), *args],
        capture_output=True,
        text=True,
        errors="replace",
    ).stdout


def words_changed(base: str, copy) -> list[tuple[str, str, str]]:
    """(key, words on main, words now) for each copy key added, removed or reworded."""

    def keys(classes) -> dict[str, str]:
        return {
            f"{item['name']}.{member['name']}": (
                " · ".join(member["words"])
                or ("(put together in code)" if member["built"] else member["same_as"])
            )
            for item in classes
            for member in item["members"]
        }

    now = keys(copy.all_copy())
    folder = copy.COPY.relative_to(ROOT)
    with tempfile.TemporaryDirectory() as scratch:
        for name in git(
            "ls-tree", "-r", "--name-only", base, "--", str(folder)
        ).split():
            (Path(scratch) / Path(name).name).write_text(git("show", f"{base}:{name}"))
        was = keys(
            [
                {**item}
                for path in sorted(Path(scratch).glob("*.dart"))
                for item in copy.parse(path)
                if item["members"]
            ]
        )
    return [
        (key, was.get(key, ""), now.get(key, ""))
        for key in sorted(set(was) | set(now))
        if was.get(key) != now.get(key)
    ]


def facts(changed: list[str], base: str) -> dict:
    guards = [path for path, _, _ in tool("guard_edits").edited_guards(base)]
    words = tool("words_added")
    return {
        "guards": guards,
        "more_words": [
            [item["name"], item["added"]]
            for item in words.grown(
                words.copy_at(base), words.by_class(words.all_copy())
            )
        ],
        "words": [list(row) for row in words_changed(base, tool("copy_page"))],
        "specs": [c for c in changed if c.startswith("docs/specs/")],
        "screen_code": [
            c
            for c in changed
            if c.startswith(SPEC_FOR) and not c.endswith((".g.dart", ".freezed.dart"))
        ],
    }


def to_come(state: dict) -> list[dict]:
    """The steps that run or will: on a draft not those GitHub answers for."""
    return [
        s
        for s in state["steps"]
        if s["status"] in (RUNNING, WAITING)
        and not (state.get("draft") and s.get("github"))
    ]


def on_a_draft(state: dict) -> str:
    """What a hand-over on a draft ends with, once no other step is left; else ""."""
    return "" if state.get("tree") or to_come(state) else state.get("draft", "")


def verdict(state: dict) -> str:
    """READY, FAILED, RUNNING or STOPPED: what the tip's steps add up to. READY needs the
    last look at the worktree to have found the tip's files (tool/handover_run.py's `look`)
    and a passed pictures step to have its pictures; on a draft nothing is READY."""
    shots = state.get("pictures")
    statuses = [
        WAITING
        if s["what"] == PICTURES and s["status"] == PASSED and not shots
        else s["status"]
        for s in state["steps"]
    ]
    if FAILED in statuses or (shots or {}).get("missing"):
        return "FAILED"
    if state.get("tree") or on_a_draft(state):
        return "STOPPED"
    if all(s == PASSED for s in statuses):
        return "READY"
    if state.get("run", {}).get("stopped"):
        return "STOPPED"
    return "RUNNING"


def stopped_why(state: dict) -> str:
    return state.get("tree") or state.get("run", {}).get("stopped") or "it was stopped"


def finished(state: dict) -> bool:
    return verdict(state) != "RUNNING"


def first_line(state: dict) -> str:
    """Starts `**READY` only when every step passed on the tip; every other first line
    starts `**NOT READY` and says why: FAILED, STILL RUNNING or STOPPED."""
    said = verdict(state)
    word = "READY" if said == "READY" else "NOT READY"
    head = state["head"][:9]
    if said == "READY":
        return (
            f"**{word}**: every step passed on {head}, here or on GitHub, and every reached"
            " state was drawn. GitHub runs every test on the pull request."
        )
    if said == "FAILED":
        bad = next((s for s in state["steps"] if s["status"] == FAILED), None)
        if bad is None:
            return f"**{word}**: FAILED to draw states on {head}: see Screens."
        why = bad.get("first_failure") or "see its log"
        again = (
            " A failure on this commit is kept: `just handover --again <file>` runs it again."
            if bad.get("part") == "slow"
            else ""
        )
        if bad.get("by") == GITHUB:
            again = (
                " Once GitHub has run it again on this commit, `just handover --again"
                " <file>` asks again."
            )
        left = to_come(state)
        if left and not state.get("run", {}).get("stopped"):
            again += f" {len(left)} more steps still run; this file is rewritten as each ends."
        return f"**{word}**: `{bad['what']}` FAILED on {head}: {why}{again}"
    if said == "STOPPED" and on_a_draft(state):
        return f"**{word}**: STOPPED on {head}: {on_a_draft(state)}."
    if said == "STOPPED":
        return (
            f"**{word}**: STOPPED: not every step ran on {head}'s files ({stopped_why(state)})."
            + (" Commit or remove what differs, then" if state.get("tree") else " Run")
            + " `just handover <file>` again."
        )
    left = to_come(state)
    now = next((s for s in left if s["status"] == RUNNING), None)
    return (
        f"**{word}**: STILL RUNNING at {time.strftime('%H:%M', time.gmtime())} UTC:"
        f" {len(left)} of {len(state['steps'])} steps on {head}"
        " have not finished"
        + (f" (now: {now['what']})" if now else "")
        + ". This file is rewritten as each step ends; `just handover --wait <file>` waits."
    )


def cell(text: str) -> str:
    return (text or "(none)").replace("|", "\\|").replace("\n", " ")


def step_rows(state: dict) -> list[str]:
    out = ["| Result | Time | Where | Step |", "|---|---|---|---|"]
    for s in state["steps"]:
        if s["status"] == RUNNING:
            took = f"{time.time() - s.get('since', time.time()):.0f} s so far"
        elif s["status"] in (PASSED, FAILED):
            took = f"{s['seconds']} s"
        else:
            took = "-"
        if "at" in s and took != "-":
            took += f", from {s['at']} s"
        shown = {PASSED: "passed", FAILED: "**FAILED**"}.get(s["status"], s["status"])
        note = " (passed earlier on this same commit)" if s.get("kept") else ""
        if s.get("kept") == IN_PIECE_CHECK:
            took, note = "-", " (passed in `just piece-check`; nothing it sees changed)"
        if s.get("here"):
            note += f" (run here: {cell(s['here'])})"
        by = GITHUB if s.get("by") == GITHUB or s.get("github") else "here"
        if s.get("github") and s["status"] == WAITING:
            held = "not asked on a draft:" if state.get("draft") else "waiting for"
            shown = f"{held} {', '.join(s['github'])}"
        where = " (background)" if s.get("part") == "slow" and by == "here" else ""
        out.append(f"| {shown} | {took} | {by} | {cell(s['what'])}{where}{note} |")
    if state.get("github"):
        out.append(f"\n- {state['github']}.")
    for s in state["steps"]:
        if s["status"] == FAILED:
            out.append(
                f"- First failure of `{s['what']}`: `{cell(s.get('first_failure', ''))}`"
            )
        if s.get("log") and s["status"] in (FAILED, RUNNING):
            out.append(f"- The output of `{s['what']}`: `{s['log']}`")
    if state.get("log"):
        out.append(f"- The background run's own log: `{state['log']}`")
    for stretch in state.get("foreground", []):
        out.append(
            f"- Waited in the foreground: {stretch['seconds']} s ({stretch['what']};"
            f" the bound is {state['bound']} s, tool/foreground.py)."
        )
    return out


def screens(state: dict) -> list[str]:
    unseen = state.get("not_drawable") or []
    if not unseen:
        return drawn(state)
    return [
        *drawn(state),
        "",
        "**Seen by players, not drawable here** (no catalogue state draws them: check"
        " them another way, such as `just web-smoke` or playing the build): "
        + ", ".join(f"`{f}`" for f in unseen),
    ]


def drawn(state: dict) -> list[str]:
    states, shots = state.get("states") or [], state.get("pictures")
    why = state.get("why_all")
    if not states:
        return [f"Nothing drawn: {why}." if why else "Nothing drawn."]
    out = [
        f"{len(states)} catalogue states can be reached by this change"
        + (f" ({why})" if why else "")
        + "."
    ]
    if not shots:
        return [
            *out,
            "- Not drawn yet: the contact sheets appear here when that step ends.",
        ]
    out.append(
        f"- Pixels changed in {len(shots['changed'])}: "
        + (", ".join(f"`{s}`" for s in shots["changed"]) or "none")
    )
    if shots["new"]:
        out.append(
            "- New (main has no such state): "
            + ", ".join(f"`{s}`" for s in shots["new"])
        )
    if shots["missing"]:
        out.append(
            "- **FAILED to draw**: " + ", ".join(f"`{s}`" for s in shots["missing"])
        )
    gone = set(shots["changed"]) | set(shots["new"]) | set(shots["missing"])
    same = [s for s in states if s not in gone]
    out.append(
        f"- Identical to main at both sizes ({len(same)}): "
        + (", ".join(f"`{s}`" for s in same) or "none")
    )
    if shots.get("sheets"):
        folder = Path(shots["sheets"][0]).parent  # they stand beside their sheets
        out.append(
            f"- Each changed state alone, full size: `{folder}/<state>-<width>x<height>.png`"
        )
    for state_name, was, now in shots.get("wordier", []):
        out.append(
            f"- More words on screen at once: `{state_name}` shows {now}, main shows {was}."
        )
    return out


def for_the_pull_request(found: dict) -> list[str]:
    out = []
    if found["guards"]:
        out += [
            "This change edits guard files. The description needs, under `Guards changed`:",
            "",
            "```",
            "Guards changed",
            *[f"- {Path(g).name}: <why, in a sentence>" for g in found["guards"]],
            "```",
        ]
    else:
        out.append("No guard file is edited: no `Guards changed` section needed.")
    if found.get("more_words"):
        out += [
            "",
            "This change adds words a player reads. The description needs, under `Words added`:",
            "",
            "```",
            "Words added",
            *[
                f"- {name}: <why, in a sentence>   (+{added})"
                for name, added in found["more_words"]
            ],
            "```",
        ]
    return out


def spec_lines(found: dict) -> list[str]:
    if found["specs"]:
        said = "Spec files changed: " + ", ".join(f"`{s}`" for s in found["specs"])
    elif found["screen_code"]:
        said = (
            f"**No spec file changed**, though {len(found['screen_code'])} screen or copy files did"
            f" (the first: `{found['screen_code'][0]}`). Either the spec already says this, or it"
            " is now out of date: say which."
        )
    else:
        said = "No screen or copy file changed, and no spec file."
    return [said]


def render(state: dict) -> str:
    """The whole file, as text."""
    found = state["found"]
    head = state["head"][:9]
    out = [first_line(state), "", f"# Hand-over: {state['branch']} at {head}", ""]
    sheets = (state.get("pictures") or {}).get("sheets") or []
    if sheets:
        out += [
            "",
            "Look first (main | this change | changed pixels in red, at 412x915 and 360x640):",
        ]
        out += [f"- {sheet}" for sheet in sheets]
    out += [
        "",
        "## Ready",
        "",
        f"- Committed and pushed: `origin/{state['branch']}` is {head}.",
        f"- Merges with main without a conflict ({state['behind']} commits behind it).",
        "",
        f"## Checks, run on {head}",
        "",
        *step_rows(state),
        *(f"- {line[0].upper()}{line[1:]}." for line in state.get("left_out", [])),
        "",
        "## Screens",
        "",
        *screens(state),
        "",
        "## For the pull request",
        "",
        *for_the_pull_request(found),
        "",
        "## Words",
        "",
    ]
    if found["words"]:
        out += ["| Key | On main | Now |", "|---|---|---|"]
        out += [
            f"| `{key}` | {cell(was)} | {cell(now)} |"
            for key, was, now in found["words"]
        ]
    else:
        out.append("No word a player reads changed.")
    out += ["", "## Spec", "", *spec_lines(found)]
    out += ["", f"## Changed files ({len(state['changed'])})", ""]
    out += [f"- `{name}`" for name in state["changed"]]
    return "\n".join(out) + "\n"


def write(state: dict, paths: list[Path]) -> str:
    """Writes the file to each of `paths` (whole, never half: a reader may open it at any
    moment) and returns the verdict."""
    text = render(state)
    for path in paths:
        whole(path, text)
    return verdict(state)
