"""What a release carried, in the words the release job's summary shows (tool/promote_live.py)."""

import re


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


def fix_a_skipped_round(sha: str) -> str:
    """Main skipped its checks on a proof that can no longer be read: what to do about it."""
    return (
        f"main's checks of {sha[:10]} were skipped because the same files had already passed,"
        " and that could not be confirmed now. Main is not red: nothing failed. Nothing moved,"
        " so players keep the last green build. To put it live, open Actions on GitHub:"
        f'\n  1. "Backend Tests", the run of {sha[:10]}: "Re-run all jobs"'
        f'\n  2. "Flutter Tests", the run of {sha[:10]}: "Re-run all jobs"'
        f'\n  3. when both are green, "Deployed Check", the run of {sha[:10]}: "Re-run all jobs"'
        "\nThe next merge to main puts it live too."
    )
