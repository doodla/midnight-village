"""What a release says: what it carried, in the words the release job's summary shows, and
what the job's next steps read (tool/promote_live.py)."""

import os
import re
import time


def release_note(mine: list[str], before: list[str], known: bool) -> str:
    """`mine` and `before`: `<commit> <subject>` lines, newest first: what this release
    carries, and what is live already but passed no live check since. `known`: whether the
    last passed live check could be read. Ends with the one command that undoes the release."""
    tail = [re.search(r"\(#(\d+)\)$", line) for line in mine]
    names = [m[1] if m else line.split()[0] for m, line in zip(tail, mine, strict=True)]
    words = [f"This release carries {len(mine)} change(s):", *(f"  {m}" for m in mine)]
    if not known:
        words.append("(Whether what was live before it had passed is not known.)")
    if before:
        words += [
            "Already live, but no live check has passed since, so look at these too:",
            *(f"  {m}" for m in before),
        ]
    words.append(
        f"To undo it: `just revert-release {' '.join(names)}`"
        " (or only the one that broke it), then merge that pull request."
    )
    return "\n".join(words)


def tell(**outputs: str) -> None:
    """To the job's next steps, at once: a step that fails later has still said it."""
    path = os.environ.get("GITHUB_OUTPUT")
    if not path:
        return
    with open(path, "a") as handle:
        for name, text in outputs.items():
            if "\n" in text:
                end = f"END_{time.time_ns()}"  # a subject cannot close the block early
                handle.write(f"{name}<<{end}\n{text}\n{end}\n")
            else:
                handle.write(f"{name}={text}\n")


def who_goes_on(newer: dict) -> str:
    """The newer release, for somebody who asks why this one did nothing."""
    name = f"{newer['html_url']} (number {newer['run_number']}"
    if newer["status"] != "completed":
        return f"{name}, not ended yet)."
    return (
        f"{name}, ended: {newer['conclusion']})."
        " To release again, run that one again, not this one."
    )


def step_aside(newer: str, left: str = "nothing moved here") -> int:
    """An overtaken release ends without a word of its own on what is live."""
    said = f"OVERTAKEN: {left}. The newest release carries this one: {newer}"
    if os.environ.get("GITHUB_EVENT_NAME") == "workflow_dispatch":
        said += " To have the live game tried, start it again by hand."
    print(said)
    if summary := os.environ.get("GITHUB_STEP_SUMMARY"):
        with open(summary, "a") as handle:
            handle.write(f"{said}\n")
    tell(overtaken="true")
    return 0


def fix_a_skipped_round(sha: str, doubt: str) -> str:
    """Main skipped its checks on a proof that does not hold now: what to do about it. Not
    that main is green: an older round may be red under the skipped one."""
    return (
        f"main's checks of {sha[:10]} were skipped because the same files had already passed,"
        f" and that could not be confirmed now: {doubt}. Nothing moved, so players keep the"
        " last green build. To put it live, open Actions on GitHub:"
        f'\n  1. "Backend Tests", the run of {sha[:10]}: "Re-run all jobs"'
        f'\n  2. "Flutter Tests", the run of {sha[:10]}: "Re-run all jobs"'
        '\n  3. when both are green, the newest "Deployed Check", the top one of its list'
        ' (an older one steps aside): "Re-run all jobs"'
        "\nThe next merge to main puts it live too."
    )
