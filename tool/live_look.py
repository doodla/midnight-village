#!/usr/bin/env -S uv run --quiet --script
# /// script
# requires-python = ">=3.14"
# dependencies = []
# ///
"""Is there anything new on the live game to look at? The step of "Deployed Check" between
moving the live branches and playing a game on them (tool/deployed_check.py), so that a merge
that sends nothing to players does not wake the live server.

It says no (`look=no` in $GITHUB_OUTPUT, one line in the log) only when what BOTH live branches
hold has already passed a look: the last "Deployed Check" to end on main passed, at a
commit that contains them. So a release this run made, one whose own look was cut off by the
next merge, and one whose look failed are all looked at. A run that was cut off counts as one
that did not pass, whatever it was doing: GitHub keeps one row for a run, so a failure that
was repeated and cut off is no longer to be seen. A green run therefore always means
that what was live then has passed a look, in that run or before it: tool/live_proof.py, the
release tool and "main is red" read it so.

Everything else looks, as before: a run started or repeated by a person, any answer from
GitHub that is not understood. A move that failed or was refused ends the job red before this.

usage: tool/live_look.py --server <sha> --app <sha>     (what each live branch holds)
"""

import os
import sys
from http.client import HTTPException
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import promote_live
from live_proof import LIVE_CHECK, Doubt, Proof, _text


def looked_at(proof: Proof, live: list[str]) -> str:
    """The run that already passed on all of `live`; a doubt says why there is none."""
    last = max(
        # a run by hand may have skipped its waits: its failure counts, its success does not
        (
            r
            for r in proof.on_main(LIVE_CHECK)
            if r.get("status") == "completed"
            and (r.get("event") == "push" or r.get("conclusion") != "success")
        ),
        key=lambda r: _text(r, "updated_at"),  # one repeated later ended later
        default=None,
    )
    if last is None:
        raise Doubt("no look to go by")
    at = _text(last, "head_sha")
    if last.get("conclusion") != "success":
        raise Doubt(f"the last look, at {at[:10]}, ended {last.get('conclusion')}")
    for commit in live:
        if not proof.holds(commit, at):
            raise Doubt(f"{commit[:10] or 'a live branch'} has not passed a look yet")
    return at


def why_look(live: list[str], event: str, attempt: str) -> str:
    """Why the live game is looked at; '' when it need not be."""
    if event != "push" or attempt != "1":
        return "a person started this run"

    def get(path: str) -> object:
        status, body = promote_live.ask_github(path)
        if status != 200:
            raise Doubt(f"GitHub answered {status}")
        return body

    try:
        # (an older merge's run that came late moves a branch to a commit an earlier pass holds)
        if promote_live.git("rev-parse", "HEAD").stdout.strip() in live:
            return "this run sent it out"
        repo = os.environ.get("GITHUB_REPOSITORY", "")
        at = looked_at(Proof(promote_live.git, get, repo, []), live)
    except (Doubt, promote_live.Refused) as why:
        return str(why)
    except (
        HTTPException,
        OSError,
        LookupError,
        TypeError,
        ValueError,
        AttributeError,
    ) as e:
        return f"GitHub's answer was not understood ({e!r})"
    print(
        "This merge sent nothing to players, and what is live passed its look at"
        f" {at[:10]}: no request is made to the live game."
    )
    return ""


def main(argv: list[str]) -> int:
    live = [
        argv[argv.index(side) + 1] if side in argv[:-1] else ""
        for side in ("--server", "--app")
    ]
    why = why_look(
        live,
        os.environ.get("GITHUB_EVENT_NAME", ""),
        os.environ.get("GITHUB_RUN_ATTEMPT", ""),
    )
    if why:
        print(f"Looking at the live game: {why}.")
    promote_live.tell(look="yes" if why else "no")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
