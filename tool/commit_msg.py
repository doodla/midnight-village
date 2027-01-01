"""Check the subject of a commit, and the title of a pull request, which becomes one.

Usage: commit_msg.py <message file> (what git hands the commit-msg hook), or
       commit_msg.py --title        (GitHub: PR_TITLE, on a pull request's run).
Exit 0 when the subject is fine; exit 1 and say why when it is not.
Git's own subjects for merges and reverts, and fixup!/squash! subjects, pass; of these a
pull request's title may only be a revert.
Tested by .claude/hooks/test_gate_routing.sh.
"""

import os
import re
import sys
from pathlib import Path

TYPES = ("feat", "fix", "perf", "test", "refactor", "docs", "ci", "chore")
SUBJECT = re.compile(r"^({})(\([^()\s][^()]*\))?: (\S+)".format("|".join(TYPES)))
BACK = r'Revert "|Reapply "'  # git's own, and GitHub's "Revert" button's
ALSO_OK = re.compile(rf"^(Merge |{BACK}|fixup! |squash! |amend! )")
TITLE_OK = re.compile(rf"^({BACK})")
# GitHub adds " (#1234)" to a squash commit; 65 keeps the whole line under 72.
LONGEST = 65
NUMBER = re.compile(r" \(#\d+\)$")
# A subject starts with what the change does, so never with one of these.
NOT_A_VERB = set(
    "a an the no not every each all any some one two what when who how where"
    " it its our we you your they their he his she her my this that these those"
    " there nothing nobody".split()
)
GOOD = "fix(auth): isolate sign-ins between browser tabs"


def subject_of(text):
    """The first line that is neither blank nor a git comment."""
    for line in text.splitlines():
        if line.strip() and not line.startswith("#"):
            return line.strip()
    return ""


def wrong_with(subject, also_ok=ALSO_OK):
    """What to change in `subject`, or an empty string."""
    if also_ok.match(subject):
        return ""
    found = SUBJECT.match(subject)
    if not found:
        return f"does not follow `type(scope): verb what` (types: {', '.join(TYPES)})"
    length = len(NUMBER.sub("", subject))
    if length > LONGEST:
        return f"is {length} characters long (at most {LONGEST})"
    first = re.split("['\u2019]", found[3].strip("\"'`"))[0].strip(',.:;"`').lower()
    if first in NOT_A_VERB:
        return f'starts with "{found[3]}", not with what the change does'
    return ""


def main(argv):
    if len(argv) != 2:
        print("usage: commit_msg.py <message file> | --title")
        return 1
    if argv[1] == "--title":
        if os.environ.get("GITHUB_EVENT_NAME") != "pull_request":
            return 0  # no pull request here, or its title was read there
        what, subject = "pull request title", os.environ.get("PR_TITLE", "")
        wrong = wrong_with(subject, TITLE_OK)
    else:
        text = Path(argv[1]).read_text(errors="replace")
        what, subject = "commit subject", subject_of(text)
        wrong = wrong_with(subject)
    if not wrong:
        return 0
    print(
        f"BLOCKED: {what} {subject!r} {wrong}.\n"
        f'It completes "This change will ...", for example: {GOOD}'
    )
    return 1


if __name__ == "__main__":
    sys.exit(main(sys.argv))
