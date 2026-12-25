"""The cards the game offers the host to take out or put in, and the tap that does it.

One table of four whose own set is for six, recorded after every other table
(``record_all`` calls it last), so no earlier sample's ids, codes or clocks move.
"""

from __future__ import annotations

from .recorder import Recording
from .scenarios import CREATE, JOIN, LOBBY, START, _join, _sign_in

USE_OFFER = "/lobbies/{code}/use-offer/"
FOUR = ["Ana", "Ben", "Cleo", "Dev"]
FOR_SIX = {
    "Werewolf": 2,
    "Seer": 1,
    "Robber": 1,
    "Troublemaker": 1,
    "Insomniac": 1,
    "Villager": 3,
}


def offer_table(run: Recording) -> None:
    """The lobby code is taken from the create's answer (as the pass table's)."""
    t = run.table()
    _sign_in(t, [*FOUR, "Eli"])
    before = {**FOR_SIX, "Insomniac": 0}
    settings = {"deck": "custom", "roles": before, "seats": 6}
    table = {"game_type": "onuw", "defaults": "v2", "settings": settings}
    t.code = t.call("POST", "Ana", CREATE, table)["code"]
    _join(t, FOUR[1:])
    # Put in by hand: noted, and the last to go.
    t.call("PATCH", "Ana", LOBBY, {"settings": {"roles": FOR_SIX}})

    shown = t.record(
        "lobby/offer_for_fewer",
        "GET",
        "Ana",
        LOBBY,
        status=200,
        about="An own set for six at a table set for six, and four are here: "
        "`deal.offer` has the cards to take out and `seats`, the number it is for.",
    )
    offer = {"offer": shown["deal"]["offer"]}
    t.record(
        "lobby/use_offer_not_host",
        "POST",
        "Ben",
        USE_OFFER,
        offer,
        status=403,
        about="A guest cannot use the offer.",
    )
    t.record(
        "lobby/use_offer_bad_request",
        "POST",
        "Ana",
        USE_OFFER,
        {},
        status=400,
        about="A use-offer without the offer.",
    )
    t.record(
        "lobby/use_offer",
        "POST",
        "Ana",
        USE_OFFER,
        offer,
        status=200,
        about="The host uses the offer: the cards and the number change together, and "
        "every phone there hears the same body as `lobby_update`.",
    )
    t.record(
        "lobby/use_offer_moved",
        "POST",
        "Ana",
        USE_OFFER,
        offer,
        status=409,
        about="An offer the game no longer makes, here the same tap again: "
        "`offer_moved`, nothing changes.",
    )
    t.record(
        "lobby/settings_offer",
        "PATCH",
        "Ana",
        LOBBY,
        {"settings": {"roles": {**FOR_SIX, "Villager": 2}, "seats": 5}},
        status=200,
        about="Set for five with cards for five while four are here: a change's answer "
        "carries the offer too.",
    )
    for_four = {"roles": {**FOR_SIX, "Villager": 1}, "seats": None}
    t.call("PATCH", "Ana", LOBBY, {"settings": for_four})
    t.call("POST", "Eli", JOIN)
    more = t.record(
        "lobby/offer_for_more",
        "GET",
        "Ana",
        LOBBY,
        status=200,
        about="An open table that one more joined: `deal.offer` has the card to put in.",
    )
    t.call("POST", "Ana", USE_OFFER, {"offer": more["deal"]["offer"]})
    auto = {"deck": "auto", "deck_chip": "classic", "seats": 6}
    fewer = t.record(
        "lobby/offer_automatic",
        "PATCH",
        "Ana",
        LOBBY,
        {"settings": auto},
        status=200,
        about="The automatic deck for six while five are here: `deal.offer` has what goes "
        "and what comes with the number; used, the deck stays automatic.",
    )
    t.record(
        "lobby/use_offer_automatic",
        "POST",
        "Ana",
        USE_OFFER,
        {"offer": fewer["deal"]["offer"]},
        status=200,
        about="The same used: the number changes, and the server builds its deck for it.",
    )
    t.call("POST", "Ana", START)
    t.record(
        "lobby/use_offer_in_game",
        "POST",
        "Ana",
        USE_OFFER,
        offer,
        status=409,
        about="A use-offer once the game is dealt: nothing changes.",
    )
