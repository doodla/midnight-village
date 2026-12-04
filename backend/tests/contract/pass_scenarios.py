"""A Robber who keeps her card: her pass, its answer and her talk, beside a
Villager's talk at the same table.

One three-player table, recorded after every other table (``record_all`` calls
it last), so no earlier sample's ids, codes or clocks move.
"""

from __future__ import annotations

from .recorder import Recording
from .scenarios import ACTION, CREATE, ME, _deal_table, _join, _rest_choose, _sign_in
from .story_scenarios import _beside_me

THREE = ["Ana", "Ben", "Cleo"]


def pass_table(run: Recording) -> None:
    """The lobby code is taken from the create's answer (as the asked table's)."""
    t = run.table()
    _sign_in(t, THREE)
    created = t.call("POST", "Ana", CREATE, {"game_type": "onuw", "defaults": "v2"})
    t.code = created["code"]
    _join(t, THREE[1:])
    _deal_table(
        t,
        {"Ana": "Robber", "Ben": "Werewolf", "Cleo": "Villager"},
        ["Seer", "Troublemaker", "Villager"],
        again=False,
    )
    t.clock.advance(5)
    t.record(
        "game/me_choose_prompt_robber_keeps",
        "GET",
        "Ana",
        ME,
        status=200,
        about="/me/ in window 2: the Robber's prompt, at the table where she keeps "
        "her card.",
    )
    t.record(
        "game/choose_submitted_robber_keeps",
        "POST",
        "Ana",
        ACTION,
        {"action_type": "choose", "picks": [{"self": True}]},
        status=200,
        about="The Robber picks herself: she keeps her card and learns nothing.",
    )
    _rest_choose(t, THREE[1:])
    t.clock.advance(5)
    t.fire("{game_id}:wave:2")
    t.record(
        "game/me_discussion_choose_robber_keeps",
        "GET",
        "Ana",
        ME,
        status=200,
        about="/me/ in the talk for a Robber who kept her card.",
    )
    _beside_me(t, "Cleo", "robber_keeps")
