"""What ``POST /repeat/`` itself refuses. Every other answer of it is the ordinary
request's own, whose samples stand under that request."""

from __future__ import annotations

from .recorder import REPEAT, Recording


def repeat_refusals(run: Recording) -> None:
    t = run.table()
    envelope = {"method": "GET", "path": "/api/onuw/roles/", "body": None}
    t.record(
        "repeat/not_repeatable",
        "POST",
        "",
        REPEAT,
        {"token": "a.b.c", **envelope},
        status=400,
        about="A request that is not on the list of what may be repeated: the same "
        "answer whatever it names.",
    )
    t.record(
        "repeat/no_token",
        "POST",
        "",
        REPEAT,
        envelope,
        status=401,
        about="An envelope without a token: nobody, whatever cookies came with it.",
    )
