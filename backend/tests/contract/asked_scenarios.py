"""A late, lost request refused because a newer tap already got there (issue #16),
or because the table has dealt since (``after_game``).

One three-player table made the way the app makes it, recorded after every other
table (``record_all`` calls it last), so no earlier sample's ids, codes or clocks
move. Each refusal is a request carrying ``asked`` (the phone's tap time) older
than a tap of the same phone the server already applied: the settings PATCH,
a night pick, ready in the talk, and a vote pick. Each answers ``409 stale_request``.
Then a Leave and a Play again tapped before the deal: ``409 game_dealt``. None changes
anything. The night pick's other answers are recorded beside its own, and after them
the phone's word on "Who's with you?".
"""

from __future__ import annotations

from .recorder import Recording, Table
from .scenarios import (
    ACTION,
    CREATE,
    GAME_READY,
    LOBBY,
    ME,
    PLAY_AGAIN,
    UNKNOWN_GAME,
    VOTE,
    _choose_night,
    _deal_table,
    _join,
    _player,
    _sign_in,
    _to_vote,
)

THREE = ["Ana", "Ben", "Cleo"]
ASKS = "/onuw/games/{game_id}/asks/"


def asked_table(run: Recording) -> None:
    """The lobby code is the generator's (the run.table() slot and the generator
    are one apart since the account that is gone), so it is taken from the
    create's answer."""
    t = run.table()
    _sign_in(t, THREE)
    created = t.call("POST", "Ana", CREATE, {"game_type": "onuw", "defaults": "v2"})
    t.code = created["code"]
    _join(t, THREE[1:])

    t.call("PATCH", "Ana", LOBBY, {"settings": {"pace": "long"}, "asked": 2000})
    t.record(
        "lobby/settings_stale",
        "PATCH",
        "Ana",
        LOBBY,
        {"settings": {"pace": "quick"}, "asked": 1000},
        status=409,
        about="A settings change tapped before one already applied (`asked` older "
        "than the newest for every key it names): nothing changes, nobody hears.",
    )

    _deal_table(
        t,
        {"Ana": "Seer", "Ben": "Werewolf", "Cleo": "Villager"},
        ["Robber", "Troublemaker", "Villager"],
        again=False,
    )
    _night_picks(t)
    _night_asks(t)
    _choose_night(t, THREE, {"Ben": [{"center_index": 0}]})
    t.call("POST", "Ana", GAME_READY, {"ready": False, "asked": 2000})
    t.record(
        "game/ready_stale",
        "POST",
        "Ana",
        GAME_READY,
        {"ready": True, "asked": 1000},
        status=409,
        about="A ready tapped before a newer one already applied in this stage: "
        "nothing changes.",
    )

    _to_vote(t, THREE)
    t.call(
        "POST",
        "Ana",
        VOTE,
        {"target_player_id": t.pid("Ben"), "lock": False, "asked": 2000},
    )
    t.record(
        "game/vote_stale",
        "POST",
        "Ana",
        VOTE,
        {"target_player_id": t.pid("Cleo"), "lock": False, "asked": 1000},
        status=409,
        about="A pick tapped before a newer pick already applied: the newer pick "
        "stays.",
    )
    t.record(
        "lobby/leave_game_dealt",
        "POST",
        "Cleo",
        "/lobbies/{code}/leave/",
        {"after_game": None},
        status=409,
        about="A Leave tapped before the first deal that arrives after it "
        "(`after_game`, the game `/me/table/` named at the tap, is another one now): "
        "nothing changes.",
    )
    t.record(
        "lobby/play_again_game_dealt",
        "POST",
        "Ana",
        PLAY_AGAIN,
        {"after_game": UNKNOWN_GAME},
        status=409,
        about="A Play again tapped after an earlier game that arrives once the next "
        "is dealt: nothing changes.",
    )


def _night_picks(t: Table) -> None:
    """Ana the Seer taps cards, then confirms."""
    pick = {"action_type": "pick", "picks": [_player(t, "Cleo")]}
    t.record(
        "game/pick",
        "POST",
        "Ana",
        ACTION,
        {**pick, "asked": 2000},
        status=200,
        about="A card tapped and not confirmed: it counts if the window closes on "
        "it. Nobody else is told.",
    )
    t.record(
        "game/me_pick",
        "GET",
        "Ana",
        ME,
        status=200,
        about="/me/ after a pick: `action_prompt.picks` holds the caller's own "
        "tapped cards; nothing else moved.",
    )
    t.record(
        "game/pick_stale",
        "POST",
        "Ana",
        ACTION,
        {**pick, "picks": [], "asked": 1000},
        status=409,
        about="A pick tapped before a newer one already judged for this prompt: the "
        "newer pick stays.",
    )
    t.record(
        "game/pick_asked_missing",
        "POST",
        "Ana",
        ACTION,
        pick,
        status=400,
        about="A pick that does not say when it was tapped (`asked` is required).",
    )
    choose = {"action_type": "choose", "picks": [_player(t, "Ben")]}
    t.call("POST", "Ana", ACTION, choose)
    t.record(
        "game/pick_already_chosen",
        "POST",
        "Ana",
        ACTION,
        {**pick, "asked": 3000},
        status=409,
        about="A pick after the confirm: the confirm stands.",
    )


def _night_asks(t: Table) -> None:
    """Cleo the Villager's phone says what every phone says."""
    t.record(
        "game/asks_open",
        "POST",
        "Cleo",
        ASKS,
        {"open": True},
        status=200,
        about="The phone's \"Who's with you?\" is open: every phone says so whatever "
        "its card, and every one gets this answer.",
    )
    t.record(
        "game/asks_answered",
        "POST",
        "Cleo",
        ASKS,
        {"open": False},
        status=200,
        about="It is answered: the same answer, whoever was waited for.",
    )
    t.record(
        "game/asks_bad_body",
        "POST",
        "Cleo",
        ASKS,
        {"open": "yes"},
        status=400,
        about="A word that is not true or false.",
    )
