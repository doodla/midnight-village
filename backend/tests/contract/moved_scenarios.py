"""Two nights at the largest table, with names as long as a table may give: one
where the Robber, the Troublemaker and the Drunk each move the same player's card,
and one where every role that moves cards moves nothing.

One ten-player table, recorded after every other table (``record_all`` calls it
last), so no earlier sample's ids, codes or clocks move.
"""

from __future__ import annotations

from .recorder import Recording, Table
from .scenarios import (
    CREATE,
    _choose,
    _choose_night,
    _deal_table,
    _join,
    _lock_votes,
    _player,
    _record_results,
    _sign_in,
    _to_vote,
)

TEN = [
    "Annabelle Whitlock",
    "Rosalind Fairweather",
    "Christopher",
    "Maximiliano",
    "Bartholomew",
    "Esmeralda",
    "Penelope",
    "Wolfgang",
    "Ida",
    "Jo",
]


def moved_table(run: Recording) -> None:
    """The lobby code is taken from the create's answer (as the pass table's)."""
    t = run.table()
    _sign_in(t, TEN)
    created = t.call("POST", TEN[0], CREATE, {"game_type": "onuw", "defaults": "v2"})
    t.code = created["code"]
    _join(t, TEN[1:])
    _moved_three_times(t)
    _moved_by_nobody(t)


def _moved_three_times(t: Table) -> None:
    dealt = {
        "Annabelle Whitlock": "Robber",
        "Rosalind Fairweather": "Drunk",
        "Christopher": "Troublemaker",
        "Maximiliano": "Seer",
        "Bartholomew": "Mason",
        "Esmeralda": "Mason",
        "Penelope": "Insomniac",
        "Wolfgang": "Minion",
        "Ida": "Werewolf",
        "Jo": "Werewolf",
    }
    _deal_table(t, dealt, ["Villager", "Hunter", "Tanner"], again=False)
    _choose_night(
        t,
        TEN,
        {
            "Annabelle Whitlock": [_player(t, "Rosalind Fairweather")],
            "Christopher": [
                _player(t, "Rosalind Fairweather"),
                _player(t, "Maximiliano"),
            ],
            "Rosalind Fairweather": [{"center_index": 2}],
        },
    )
    _to_vote(t, TEN)
    _lock_votes(t, {n: "Ida" if n == "Jo" else "Jo" for n in TEN})
    _record_results(
        t,
        "results_ten_moved",
        "Ten players: the Robber, the Troublemaker and the Drunk each move the "
        "Drunk's card; a Werewolf is voted out.",
        who=TEN[0],
    )


def _moved_by_nobody(t: Table) -> None:
    """The Doppelganger copies the Robber and takes nothing, the Robber takes
    nothing, the Troublemaker is a middle card."""
    dealt = {
        "Annabelle Whitlock": "Doppelganger",
        "Rosalind Fairweather": "Robber",
        "Christopher": "Villager",
        "Maximiliano": "Seer",
        "Bartholomew": "Mason",
        "Esmeralda": "Mason",
        "Penelope": "Insomniac",
        "Wolfgang": "Minion",
        "Ida": "Werewolf",
        "Jo": "Werewolf",
    }
    _deal_table(t, dealt, ["Troublemaker", "Hunter", "Tanner"])
    t.clock.advance(3)
    _choose(t, "Annabelle Whitlock", [_player(t, "Rosalind Fairweather")])
    _choose(t, "Annabelle Whitlock", [])
    t.clock.advance(7)
    t.fire("{game_id}:wave:1")
    _choose_night(t, TEN, {})
    _to_vote(t, TEN)
    _lock_votes(t, dict(zip(TEN, [*TEN[1:], TEN[0]], strict=True)))
    _record_results(
        t,
        "results_ten_none_moved",
        "Ten players: a Doppelganger who copied the Robber and the Robber take "
        "nothing, the Troublemaker is in the centre; nobody is hanged.",
        who=TEN[0],
    )
