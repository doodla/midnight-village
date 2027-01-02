"""
A guest leaves the table while its game runs, and the way back into that game.

To leave is what an ended grace period is, at once: whatever the table's grace period is
and even with a line open. Their lines at the table then close with 4012. The code lets
the same account back into the same seat of the same game while it runs; after it, and
for anybody else, a join is a join. ``progress.left`` names who has no seat any more.

The stages are played on a table whose timers a test fires; the lines are real sockets;
two requests at once are real threads on real connections.
"""

from __future__ import annotations

import asyncio
import threading
from collections.abc import Callable, Generator
from typing import Any
from unittest.mock import patch

from django.db import connection, connections
from django.test.utils import CaptureQueriesContext
from django.urls import reverse

import pytest
from asgiref.sync import async_to_sync
from channels.db import database_sync_to_async
from channels.layers import get_channel_layer

from apps.core import failures, leaving
from apps.core.effects import send_after_commit
from apps.core.models import Lobby, LobbyMember, LobbySocket, User
from apps.observe.models import ServerCount
from apps.onuw import game_presence, voting
from apps.onuw.consumers import GameConsumer
from apps.onuw.engine.roles import ROLE_REGISTRY
from apps.onuw.models import Game, Phase, PlayerRole, SocketPresence
from apps.onuw.protocol import stage_token
from tests.core.test_take_off import (
    Told,
    _line,
    _still_open,
    _to_the_close,
    member,
    post,
    stay,
    tap,
)
from tests.onuw.test_leave_at_once import (
    AGAIN,
    CREATE,
    DEALT,
    DONE,
    JOIN,
    LEAVE,
    NEXT,
    NOT_THERE,
    OTHER,
    OWNER,
    PATIENCE,
    START,
    any_number,
    around,
    nothing,
    seated,
)
from tests.onuw.test_lock_order import _against, _Sent
from tests.onuw.test_never_opened import GRACE, PEOPLE, SETTINGS, STAGES, waiting
from tests.onuw.test_never_opened import Table as Stages
from tests.onuw.test_play_again import Table
from tests.onuw.test_socket_actions import action, over_http, phone, send
from tests.sockets import dialled, signed

pytestmark = pytest.mark.integration

real = pytest.mark.django_db(transaction=True)
in_thread = database_sync_to_async
LEFT = 4012
NO_SEAT = 4004
CLOSED = (400, "lobby_closed")
ALREADY = (400, "already_in_lobby")
STAGES_THAT_COUNT = ("look", "talk", "vote")
GRACES = pytest.mark.parametrize("grace", [GRACE, 0], ids=["grace", "never_let_go"])
THE_GAME = 'FROM "onuw_game"'
THE_GAMES_LOCK = ("FOR UPDATE", THE_GAME)
THE_SEAT_GOES = 'DELETE FROM "core_lobbymember"'


@pytest.fixture
def stages(db: Any, django_capture_on_commit_callbacks: Any) -> Any:
    def make(**settings: Any) -> Stages:
        return Stages(
            django_capture_on_commit_callbacks, list(PEOPLE), {**SETTINGS, **settings}
        )

    return make


def ask(t: Stages, name: str, what: str, **body: Any) -> Any:
    return t.post(name, reverse(what, kwargs={"code": t.code}), body)


def leaves(t: Stages, name: str, **body: Any) -> None:
    reply = ask(t, name, LEAVE, **body)
    assert reply.status_code == 200, reply.data


def comes_back(t: Stages, name: str) -> dict[str, Any]:
    reply = ask(t, name, JOIN)
    assert reply.status_code == 200, reply.data
    body: dict[str, Any] = reply.json()
    return body


def everyone_at(stages: Any, stage: str, *hand: str, **settings: Any) -> Stages:
    """Every phone open, nobody done yet."""
    look = {"card_look_seconds": 60} if stage == "look" else {}
    t: Stages = stages(**look, **settings).dealt(*hand)
    t.open(*PEOPLE)
    if stage in ("talk", "vote"):
        t.at(stage)
    assert t.stage() == STAGES[stage][0]
    t.recorder.events.clear()
    return t


def ids(t: Stages, *names: str) -> list[int]:
    return [t.people[name].id for name in names]


def kinds(t: Stages) -> list[tuple[str, str]]:
    return [(group.split("_")[0], e["type"]) for group, e in t.recorder.events]


class TestTheGameGoesOnWithoutThem:
    @GRACES
    @pytest.mark.parametrize("line", ["open", "never_opened"])
    @pytest.mark.parametrize("stage", STAGES)
    def test_the_stage_that_waited_for_them_ends_at_once(
        self, stages: Any, stage: str, line: str, grace: int
    ) -> None:
        t = waiting(stages, stage, disconnect_grace_seconds=grace)
        if line == "open":
            t.open("dov")
        assert t.stage() == STAGES[stage][0]

        leaves(t, "dov")

        assert t.stage() == STAGES[stage][1]

    @GRACES
    def test_no_later_stage_waits_for_them(self, stages: Any, grace: int) -> None:
        hand = ("Seer", "Robber", "Troublemaker", "Werewolf")
        t = everyone_at(stages, "look", *hand, disconnect_grace_seconds=grace)
        leaves(t, "dov")

        for stage in STAGES:
            assert t.stage() == STAGES[stage][0]
            t.everyone_else(stage)
            assert t.stage() == STAGES[stage][1]

    @pytest.mark.parametrize("stage", STAGES)
    def test_it_is_told_as_an_ended_grace_period_is(
        self, stages: Any, stage: str
    ) -> None:
        dropped = waiting(stages, stage)
        dropped.open("dov")
        dropped.recorder.events.clear()
        dropped.drop("dov")
        gone = ("game", "player.presence")
        assert kinds(dropped) == [gone]
        dropped.later(GRACE)
        dropped.recorder.events.clear()
        dropped.fire(f":grace:{dropped.dov}")
        # Everyone's own view as the stage opens, but for the one who left.
        own = f"_player_{dropped.dov}"
        events = dropped.recorder.events
        assert [e["type"] for g, e in events if g.endswith(own)] == ["own.view"]
        events[:] = [(g, e) for g, e in events if not g.endswith(own)]
        then = kinds(dropped)
        assert then

        t = waiting(stages, stage)
        t.open("dov")
        t.recorder.events.clear()
        leaves(t, "dov")

        assert kinds(t) == [
            ("lobby", "lobby.update"),
            ("lobby", "player.left"),
            gone,
            ("lobby", "player.left_table"),
            ("game", "player.left_table"),
            *then,
        ]
        (told,) = [e for _, e in t.recorder.events if e["type"] == "player.presence"]
        assert (told["player_id"], told["connected"]) == (t.dov, False)
        players = t.recorder.events[0][1]["data"]["players"]
        assert [p["user"]["id"] for p in players] == ids(t, "ana", "ben", "cleo")

    def test_one_already_gone_leaves_too(self, stages: Any) -> None:
        t = everyone_at(stages, "talk")
        t.drop("dov")
        t.later(GRACE)
        t.fire(f":grace:{t.dov}")
        assert "left" not in t.me("ana")["progress"]

        leaves(t, "dov")

        assert t.me("ana")["progress"]["left"] == [t.dov]

    def test_a_tap_already_past_the_door_brings_nobody_back(self, stages: Any) -> None:
        """Every phone is gone and theirs never opened the game: a tap of theirs, counted
        after the leave, is no first one back, so nobody is waited for again."""
        t = stages().dealt()
        t.open("ana", "ben", "cleo")
        t.at("talk")
        for name in ("ana", "ben", "cleo"):
            t.drop(name)
        t.later(600)
        leaves(t, "dov")
        game = Game.objects.get(id=t.gid)
        before = [t.row(name).disconnected_at for name in PEOPLE]

        voting.set_ready(game, t.dov, True, stage=stage_token(game))

        assert t.row("dov").phase_ready
        assert [t.row(name).disconnected_at for name in PEOPLE] == before
        assert t.stage() == STAGES["talk"][0]

    def test_their_own_grace_timer_says_nothing_afterwards(self, stages: Any) -> None:
        t = everyone_at(stages, "talk")
        t.drop("dov")
        leaves(t, "dov")
        t.recorder.events.clear()

        t.fire(f":grace:{t.dov}")

        assert t.recorder.events == []

    def test_a_card_they_tapped_counts_as_for_one_who_is_gone(
        self, stages: Any
    ) -> None:
        logs = []
        for goes in ("drops", "leaves"):
            t = everyone_at(stages, "night", "Seer", "Villager", "Werewolf", "Robber")
            pick = [{"player_id": t.people["ana"].id}]
            assert t.choose("dov", pick).status_code == 200
            if goes == "leaves":
                leaves(t, "dov")
            else:
                t.drop("dov")
                t.later(GRACE)
                t.fire(f":grace:{t.dov}")
            t.everyone_else("night")
            assert t.stage()[0] == Phase.DISCUSSION
            cards = [t.row(name).current_role for name in PEOPLE]
            logs.append((cards, [entry["action_type"] for entry in t.log_of(t.dov)]))

        assert logs[0] == logs[1]
        assert logs[1][0] == ["Robber", "Villager", "Werewolf", "Seer"]

    @pytest.mark.parametrize("card", ["Robber", "Troublemaker", "Drunk"])
    def test_the_night_ends_as_the_last_with_a_choice_leaves(
        self, stages: Any, card: str
    ) -> None:
        """At once, with the choice the clock would have made for them, and nothing said
        of either: what the table hears is what it hears of any night's end."""
        told, chosen = {}, {}
        spare = [c for c in ("Robber", "Troublemaker", "Drunk") if c != card]
        for ends in ("by the clock", "by the leave"):
            t: Stages = stages().dealt(
                "Seer", "Villager", "Werewolf", card, center=[*spare, "Hunter"]
            )
            t.open(*PEOPLE)
            t.everyone_else("night")
            assert t.stage() == STAGES["night"][0], "it waits for them alone"
            t.recorder.events.clear()
            if ends == "by the leave":
                leaves(t, "dov")
            else:
                t.fire(":wave:2")
            assert t.stage() == STAGES["night"][1]
            # Each player's own view is theirs; the lobby's body names the whole deck.
            told[ends] = [
                event
                for group, event in t.recorder.events
                if group == f"game_{t.gid}" and event["type"] != "player.left_table"
            ]
            chosen[ends] = [entry["action_type"] for entry in t.log_of(t.dov)]
            assert (t.row("dov").current_role != card) == (card == "Drunk")

        assert chosen["by the leave"] == chosen["by the clock"]
        left, clock = told["by the leave"], told["by the clock"]
        assert left[0]["type"] == "player.presence"
        # Who left the table is in the count, by name (``progress.left``).
        assert [sorted({*e} - {"left"}) for e in left[1:]] == [sorted(e) for e in clock]
        assert [e["type"] for e in left[1:]] == [e["type"] for e in clock]
        assert not [role for role in ROLE_REGISTRY if role in repr(left)]

    def test_a_vote_they_gave_counts(self, stages: Any) -> None:
        t = everyone_at(stages, "vote")
        assert t.vote("dov", t.people["cleo"].id).status_code == 200

        leaves(t, "dov")
        t.everyone_else("vote")

        assert t.stage()[0] == Phase.RESULTS
        rows = t.get("ana", t.url("results")).data["players"]
        votes = {row["player_id"]: row["vote_target_id"] for row in rows}
        assert votes[t.dov] == t.people["cleo"].id
        assert next(r for r in rows if r["player_id"] == t.dov)["left"] is True


class TestWhoLeft:
    @GRACES
    @pytest.mark.parametrize("stage", STAGES_THAT_COUNT)
    def test_they_are_named_in_seat_order_where_the_gone_are(
        self, stages: Any, stage: str, grace: int
    ) -> None:
        t = everyone_at(stages, stage, disconnect_grace_seconds=grace)

        leaves(t, "dov")
        leaves(t, "ben")

        said = [e for _, e in t.recorder.events if e["type"] == "progress"]
        both, first = ids(t, "ben", "dov"), ids(t, "dov")
        assert [(e["left"], e["gone"], e["needed"]) for e in said] == [
            (first, first, 3),
            (both, both, 2),
        ]
        progress = t.me("ana")["progress"]
        assert (progress["left"], progress["gone"]) == (both, both)
        assert progress["pending"] == ids(t, "ana", "cleo")

    @pytest.mark.parametrize("stage", STAGES_THAT_COUNT)
    def test_one_whose_phone_is_gone_has_not_left(
        self, stages: Any, stage: str
    ) -> None:
        t = everyone_at(stages, stage)
        t.drop("cleo")
        t.later(GRACE)
        t.fire(f":grace:{t.people['cleo'].id}")
        said = [e for _, e in t.recorder.events if e["type"] == "progress"]
        assert said
        assert all("left" not in e for e in said)
        assert "left" not in t.me("ana")["progress"]

        leaves(t, "dov")

        progress = t.me("ana")["progress"]
        assert progress["gone"] == ids(t, "cleo", "dov")
        assert progress["left"] == ids(t, "dov")

    def test_the_socket_passes_it_on(self) -> None:
        said: list[dict[str, Any]] = []

        class Line(GameConsumer):
            async def send_json(self, content: Any, close: bool = False) -> None:
                said.append(content)

        count = {"stage": "talk", "done": 0, "needed": 1, "pending": [1], "gone": [2]}
        for event in (count, {**count, "left": [2]}):
            async_to_sync(Line().progress)({"type": "progress", **event})

        assert said == [
            {"type": "progress", **count},
            {"type": "progress", **count, "left": [2]},
        ]


class TestNothingShowsOfACard:
    @pytest.mark.parametrize("held", ["open", "done"])
    def test_the_night_says_and_does_the_same_whatever_they_hold(
        self, stages: Any, held: str
    ) -> None:
        """Somebody else holds the window, so it does not end with the leave."""
        seen = {}
        for card in ("Villager", "Werewolf", "Insomniac", "Robber", "Drunk"):
            t = everyone_at(stages, "night", "Seer", "Troublemaker", "Villager", card)
            before = t.me("ana")
            if held == "done" and t.me("dov")["action_prompt"]["chooses_left"]:
                t.choose("dov")
            t.recorder.events.clear()

            with CaptureQueriesContext(connection) as asked:
                left = ask(t, "dov", LEAVE)
            told = kinds(t)
            assert t.stage() == STAGES["night"][0]
            assert t.me("ana") == before
            t.recorder.events.clear()
            back = ask(t, "dov", JOIN)

            seen[card] = (
                (left.status_code, left.json()),
                told,
                len(asked),
                (back.status_code, sorted(back.json()), sorted(back.json()["game"])),
                kinds(t),
            )
        assert len({repr(each) for each in seen.values()}) == 1, seen
        assert seen["Villager"][1][-3:] == [
            ("game", "player.presence"),
            ("lobby", "player.left_table"),
            ("game", "player.left_table"),
        ]


class TestTheGameIsNotTheirsAnyMore:
    @pytest.mark.parametrize("stage", STAGES)
    def test_every_door_is_closed_as_to_a_stranger(
        self, stages: Any, stage: str
    ) -> None:
        t = everyone_at(stages, stage)
        said = t.me("dov")["stage"]
        leaves(t, "dov")
        target = t.people["ana"].id

        assert t.get("dov", t.url("game-me")).status_code == 403
        assert t.get("dov", t.url("player-list")).status_code == 403
        assert t.get("dov", reverse("onuw:current-game")).json() == {"game": None}
        assert t.get("dov", reverse("core:my-table")).json() == {"table": None}
        for name, body in (
            ("ready", {"ready": True}),
            ("vote", {"target_player_id": target, "lock": True}),
            ("night-action", {"action_type": "choose", "picks": [], "chosen": 0}),
        ):
            reply = t.post("dov", t.url(name), {**body, "stage": said})
            assert reply.status_code == 403, (name, reply.data)

    @pytest.mark.parametrize("sits_again", [False, True])
    def test_the_results_are_not_for_them(self, stages: Any, sits_again: bool) -> None:
        t = waiting(stages, "vote")
        leaves(t, "dov")
        assert t.stage()[0] == Phase.RESULTS
        if sits_again:
            assert ask(t, "dov", JOIN).json()["code"] == "lobby_closed"
            assert ask(t, "ana", AGAIN).status_code == 200
            assert "game" not in comes_back(t, "dov")
            assert (
                t.get("dov", reverse("core:my-table")).json()["table"]["game"] is None
            )

        assert t.get("dov", t.url("results")).status_code == 403
        assert t.get("dov", reverse("onuw:recent-games")).json()["games"] == []
        assert t.get("ana", t.url("results")).status_code == 200


class TestTheWayBack:
    @GRACES
    @pytest.mark.parametrize("stage", STAGES)
    def test_the_same_seat_card_and_sign_and_waited_for_again(
        self, stages: Any, stage: str, grace: int
    ) -> None:
        t = everyone_at(stages, stage, disconnect_grace_seconds=grace)
        at_table = LobbyMember.objects.get(user=t.people["dov"])
        was, row = t.me("dov"), t.row("dov")
        leaves(t, "dov")

        body = comes_back(t, "dov")

        again = LobbyMember.objects.get(user=t.people["dov"])
        assert again.pk != at_table.pk
        assert again.joined_at > at_table.joined_at
        assert again.token == at_table.token == row.token
        now = t.row("dov")
        assert (now.pk, now.seat, now.token) == (row.pk, row.seat, row.token)
        assert now.current_role == row.current_role
        me = t.me("dov")
        assert {**me, "progress": None} == {**was, "progress": None}
        game = body.pop("game")
        assert game == t.get("dov", reverse("core:my-table")).json()["table"]["game"]
        assert game["game_id"] == t.gid
        shown = t.lobby("dov")
        assert body["players"] == shown["players"]
        assert body.keys() == shown.keys()

        t.open("dov")
        t.everyone_else(stage)
        assert t.stage() == STAGES[stage][0], "it waits for them"
        if stage != "night":
            progress = t.me("ana")["progress"]
            assert "left" not in progress
            assert (progress["gone"], progress["pending"]) == ([], [t.dov])

    @pytest.mark.parametrize("stage", STAGES_THAT_COUNT)
    def test_back_without_a_line_they_have_a_grace_period_as_anyone(
        self, stages: Any, stage: str
    ) -> None:
        t = everyone_at(stages, stage)
        leaves(t, "dov")
        comes_back(t, "dov")
        t.everyone_else(stage)
        assert t.stage() == STAGES[stage][0]

        t.later(GRACE)
        t.fire(f":grace:{t.dov}")

        assert t.stage() == STAGES[stage][1]

    def test_the_table_hears_if_their_line_never_opens(self, stages: Any) -> None:
        t = everyone_at(stages, "talk")
        leaves(t, "dov")

        t.scheduled.clear()

        comes_back(t, "dov")

        checks = [(k, s) for k, s, _ in t.scheduled if k.startswith("presence:lobby:")]
        assert checks == [(f"presence:lobby:{t.lobby_row.pk}:{t.dov}", GRACE)]

    @pytest.mark.parametrize("stage", STAGES_THAT_COUNT)
    def test_the_table_is_told_the_new_count(self, stages: Any, stage: str) -> None:
        t = everyone_at(stages, stage)
        leaves(t, "dov")
        t.recorder.events.clear()

        comes_back(t, "dov")

        assert kinds(t)[:2] == [("lobby", "lobby.update"), ("lobby", "player.joined")]
        assert "game" not in t.recorder.events[0][1]["data"]
        (count,) = [e for _, e in t.recorder.events if e["type"] == "progress"]
        assert (count["needed"], count["gone"]) == (4, [])
        assert "left" not in count

    def test_a_late_copy_of_the_first_leave_spares_the_new_stay(
        self, stages: Any
    ) -> None:
        t = everyone_at(stages, "talk")
        first = t.lobby()["players"][-1]["joined_at"]
        leaves(t, "dov", joined_at=first)
        comes_back(t, "dov")

        late = ask(t, "dov", LEAVE, joined_at=first)

        assert (late.status_code, late.json()["code"]) == NOT_THERE
        assert "left" not in t.me("ana")["progress"]
        second = t.lobby()["players"][-1]["joined_at"]
        assert second != first
        leaves(t, "dov", joined_at=second)
        assert t.me("ana")["progress"]["left"] == [t.dov]

    def test_a_vote_from_before_is_still_theirs(self, stages: Any) -> None:
        t = everyone_at(stages, "vote")
        t.vote("dov", t.people["ana"].id)
        leaves(t, "dov")

        comes_back(t, "dov")

        assert t.row("dov").vote_target_id == t.people["ana"].id
        t.everyone_else("vote")
        assert t.stage()[0] == Phase.RESULTS
        assert t.get("dov", t.url("results")).status_code == 200


@pytest.fixture
def table(settings: Any, transactional_db: Any) -> Table:
    settings.DEBUG = True
    return Table()


@pytest.fixture
def told() -> Generator[Told]:
    layer = Told()
    with patch("apps.core.effects.get_channel_layer", return_value=layer):
        yield layer


def a_game(table: Table) -> str:
    reply = post(table, OWNER, START)
    assert reply.status_code == 201, reply.json()
    game_id: str = reply.json()["game_id"]
    return game_id


def the_talk(table: Table, game_id: str) -> None:
    while Game.objects.get(id=game_id).phase == Phase.NIGHT:
        assert table.staged(table.host, "onuw:wave-advance", game_id).status_code == 200


def the_vote(table: Table) -> str:
    game_id = a_game(table)
    the_talk(table, game_id)
    assert table.staged(table.host, "onuw:end-discussion", game_id).status_code == 200
    return game_id


def votes(table: Table, game_id: str, seat: int) -> int:
    target = table.ids[(seat + 1) % len(table.ids)]
    url = reverse("onuw:vote", kwargs={"game_id": game_id})
    said = {
        "target_player_id": target,
        "lock": True,
        "stage": table.stage(game_id),
    }
    status: int = table.clients[seat].post(url, said, format="json").status_code
    return status


def ends(table: Table) -> None:
    """The host ends the vote: the game is over."""
    game_id = str(Game.objects.filter(lobby__code=table.code).latest("created_at").id)
    reply = table.staged(table.host, "onuw:reveal-votes", game_id)
    assert reply.status_code == 200, reply.data


def phase(game_id: str) -> str:
    return Game.objects.get(id=game_id).phase


@real
class TestWhoMay:
    def test_the_host_may_not(self, table: Table, told: Told) -> None:
        a_game(table)
        told.sent.clear()

        assert tap(table, OWNER, LEAVE) == (409, None)

        assert told.sent == []
        assert seated(table) == set(table.ids)

    def test_a_second_leave_is_as_ever(self, table: Table, told: Told) -> None:
        a_game(table)
        assert tap(table, NEXT, LEAVE) == DONE
        told.sent.clear()

        assert tap(table, NEXT, LEAVE) == NOT_THERE
        assert told.sent == []

    def test_the_running_game_passes_and_another_does_not(self, table: Table) -> None:
        game_id = a_game(table)

        assert tap(table, NEXT, LEAVE, {"after_game": None}) == (409, "game_dealt")
        body = {"after_game": game_id, "joined_at": stay(table, NEXT)}
        assert tap(table, NEXT, LEAVE, body) == DONE

    def test_a_stranger_finds_the_table_closed(self, table: Table) -> None:
        assert tap(table, OTHER, LEAVE) == DONE
        Lobby.objects.filter(code=table.code).update(
            settings={**table.lobby().settings, "deck": "auto"}
        )
        game_id = a_game(table)
        assert tap(table, NEXT, LEAVE) == DONE

        assert tap(table, OTHER, JOIN) == CLOSED

        assert table.ids[OTHER] not in seated(table)
        assert not PlayerRole.objects.filter(
            game_id=game_id, user_id=table.ids[OTHER]
        ).exists()
        assert tap(table, NEXT, JOIN) == DONE

    def test_one_who_sat_down_elsewhere_is_pointed_there(self, table: Table) -> None:
        a_game(table)
        assert tap(table, NEXT, LEAVE) == DONE
        made = table.clients[NEXT].post(
            reverse(CREATE), {"game_type": "onuw"}, format="json"
        )
        assert made.status_code == 201

        reply = post(table, NEXT, JOIN)

        assert reply.status_code == 409
        assert reply.json()["code"] == "already_at_table"
        assert reply.json()["lobby_code"] == made.data["code"]
        assert table.ids[NEXT] not in seated(table)

    def test_one_who_came_back_is_dealt_into_the_next_game(self, table: Table) -> None:
        the_vote(table)
        assert tap(table, NEXT, LEAVE) == DONE
        assert tap(table, NEXT, JOIN) == DONE
        ends(table)
        assert tap(table, OWNER, AGAIN) == DONE

        second = a_game(table)

        assert PlayerRole.objects.filter(
            game_id=second, user_id=table.ids[NEXT]
        ).exists()

    def test_an_ordinary_leave_and_join_ask_no_more_than_before(
        self, table: Table
    ) -> None:
        """A table that waits: nothing looks at a game."""
        with CaptureQueriesContext(connection) as asked:
            assert tap(table, NEXT, LEAVE) == DONE
            assert tap(table, NEXT, JOIN) == DONE
        assert not [q for q in asked if THE_GAME in q["sql"] and "FOR UPD" in q["sql"]]


@in_thread
def _a_running_game() -> tuple[Table, str, list[User]]:
    table = any_number(5)
    users = User.objects.in_bulk(table.ids)
    return table, a_game(table), [users[pk] for pk in table.ids]


@real
class TestTheirLines:
    async def test_they_hear_it_and_all_their_lines_close(self) -> None:
        table, game_id, users = await _a_running_game()
        guest = users[NEXT]
        places = (("lobby", table.code), ("game", game_id))
        lines = [
            await _line(kind, place, guest) for kind, place in places for _ in range(2)
        ]
        others = [await _line(kind, place, users[OTHER]) for kind, place in places]

        assert await in_thread(tap)(table, NEXT, LEAVE) == DONE

        for line, (kind, _) in zip(
            lines, [p for p in places for _ in range(2)], strict=True
        ):
            frames, code = await _to_the_close(line)
            assert code == LEFT
            if kind == "lobby":
                assert [f["type"] for f in frames][-2:] == [
                    "lobby_update",
                    "player_left",
                ]

        def what_is_left() -> tuple:
            row = PlayerRole.objects.get(game_id=game_id, user=guest)
            return (
                row.disconnected_at is not None,
                LobbySocket.objects.filter(user=guest).count(),
                SocketPresence.objects.filter(user=guest).count(),
            )

        assert await in_thread(what_is_left)() == (True, 0, 0)
        for line in others:
            assert await _still_open(line)
            await line.disconnect()

    async def test_a_line_that_opens_afterwards_finds_no_seat(self) -> None:
        table, game_id, users = await _a_running_game()
        assert await in_thread(tap)(table, NEXT, LEAVE) == DONE

        for kind, place in (("lobby", table.code), ("game", game_id)):
            late = dialled(f"/ws/{kind}/{place}/", signed(users[NEXT]))
            assert await late.connect(timeout=10) == (False, NO_SEAT)

        assert await in_thread(tap)(table, NEXT, JOIN) == DONE
        for kind, place in (("lobby", table.code), ("game", game_id)):
            line = await _line(kind, place, users[NEXT])
            assert await _still_open(line)
            await line.disconnect()

    async def test_only_who_left_is_asked_about_twice_as_a_line_opens(self) -> None:
        table, game_id, users = await _a_running_game()
        look = vars(GameConsumer)["_refusal"]
        asked = []

        async def count(self: Any, *args: Any) -> int | None:
            asked.append(args)
            refused: int | None = await look(self, *args)
            return refused

        assert await in_thread(tap)(table, NEXT, LEAVE) == DONE
        with patch.object(GameConsumer, "_refusal", count):
            line = await _line("game", game_id, users[OTHER])
            await line.disconnect()
            assert asked == []
            late = dialled(f"/ws/game/{game_id}/", signed(users[NEXT]))
            assert await late.connect(timeout=10) == (False, NO_SEAT)
        assert asked == [(game_id, users[NEXT].pk)]

    @pytest.mark.parametrize("query", [b"", b"&actions=1"], ids=["reads", "acts"])
    async def test_a_game_line_that_was_just_opening_is_not_left_open(
        self, query: bytes
    ) -> None:
        table, game_id, users = await _a_running_game()
        register = game_presence.register_connection

        def they_leave_first(*args: Any) -> bool:
            with patch.object(leaving, "send_after_commit"):  # the close is lost
                assert aside(lambda: tap(table, NEXT, LEAVE)) == DONE
            return register(*args)

        line = dialled(f"/ws/game/{game_id}/", signed(users[NEXT]), query)
        with patch.object(game_presence, "register_connection", they_leave_first):
            assert (await line.connect(timeout=10))[0]
            assert (await _to_the_close(line))[1] == NO_SEAT
        await asyncio.gather(*failures._telling)

        def what_is_left() -> tuple:
            return (
                SocketPresence.objects.filter(user=users[NEXT]).count(),
                ServerCount.objects.filter(word="socket_failed").count(),
            )

        assert await in_thread(what_is_left)() == (0, 0)

    async def test_a_tap_over_a_line_still_open_is_refused_as_over_http(self) -> None:
        table, game_id, users = await _a_running_game()
        guest, game = users[NEXT], await Game.objects.aget(id=game_id)
        stage = await in_thread(stage_token)(game)
        register, counted = game_presence.register_connection, threading.Event()

        def then_say_so(*args: Any) -> bool:
            came = register(*args)
            counted.set()
            return came

        counting = patch.object(game_presence, "register_connection", then_say_so)
        with counting:
            async with phone(game, guest) as line:
                # Not counted yet, it would be closed by its own registration.
                assert await asyncio.to_thread(counted.wait, 10)
                with patch.object(leaving, "send_after_commit"):  # the close is lost
                    assert await in_thread(tap)(table, NEXT, LEAVE) == DONE
                for number, (kind, body) in enumerate(
                    {
                        "action": {"action_type": "choose", "picks": [], "chosen": 0},
                        "ready": {"ready": True, "asked": 1},
                        "vote": {"target_player_id": None, "lock": True, "asked": 1},
                        "night-results/seen": {"seen": 0},
                    }.items(),
                    start=1,
                ):
                    if kind != "night-results/seen":
                        body = {**body, "stage": stage}
                    tapped = action(kind, body, number)
                    reply = await send(line, tapped)
                    assert reply["status"] == 403, reply
                    assert reply == await over_http(game, guest, tapped)

    async def test_a_beat_just_before_the_close_brings_nobody_back(self) -> None:
        table, game_id, users = await _a_running_game()
        line = await _line("game", game_id, users[NEXT])
        look = vars(GameConsumer.__mro__[1])["_is_seated"]

        async def after_a_beat(self: Any, *args: Any) -> bool:
            await self._beat_db()
            sits: bool = await look(self, *args)
            return sits

        with patch.object(GameConsumer, "_is_seated", after_a_beat):
            assert await in_thread(tap)(table, NEXT, LEAVE) == DONE
            assert (await _to_the_close(line))[1] == LEFT

        def what_is_left() -> tuple:
            row = PlayerRole.objects.get(game_id=game_id, user=users[NEXT])
            rows = SocketPresence.objects.filter(user=users[NEXT])
            return row.has_left, row.disconnected_at is None, rows.count()

        assert await in_thread(what_is_left)() == (True, False, 0)

    @pytest.mark.parametrize("kind", ["lobby", "game"])
    async def test_when_the_close_is_lost_the_next_beat_closes_the_line(
        self, settings: Any, kind: str
    ) -> None:
        settings.ONUW_PRESENCE_HEARTBEAT_SECONDS = 0.05
        table, game_id, users = await _a_running_game()
        place = table.code if kind == "lobby" else game_id
        line = await _line(kind, place, users[NEXT])
        other = await _line(kind, place, users[OTHER])
        lost = []

        def all_but_the_close(messages: list[tuple[str, dict[str, Any]]]) -> None:
            kept = [m for m in messages if m[1]["type"] != "player.left_table"]
            lost.extend(m for m in messages if m not in kept)
            send_after_commit(kept)

        with patch.object(leaving, "send_after_commit", all_but_the_close):
            assert await in_thread(tap)(table, NEXT, LEAVE) == DONE
        assert lost

        async with asyncio.timeout(10):
            while (said := await line.receive_output(timeout=10))[
                "type"
            ] == "websocket.send":
                pass
        assert said["code"] == LEFT
        news = {"type": "player.left", "player_id": users[3].pk}
        await get_channel_layer().group_send(f"{kind}_{place}", news)
        await line.wait(timeout=10)
        assert line.output_queue.empty(), line.output_queue.get_nowait()
        assert await _still_open(other)
        await other.disconnect()


def aside(work: Callable[[], Any]) -> Any:
    """``work`` on a thread and a connection of its own, to its end."""
    done: list[Any] = []

    def run() -> None:
        try:
            done.append(work())
        except Exception as error:
            done.append(error)
        finally:
            connections.close_all()

    thread = threading.Thread(target=run, daemon=True)
    thread.start()
    thread.join(PATIENCE)
    assert done, "it never ended"
    if isinstance(done[0], Exception):
        raise done[0]
    return done[0]


def just_before_the_game_is_locked(
    work: Callable[[], Any], meanwhile: Callable[[], Any]
) -> Any:
    with around(THE_GAMES_LOCK, lambda: aside(meanwhile), nothing):
        return work()


def beside(
    first: Callable[[], Any], second: Callable[[], Any], step: str = THE_GAME
) -> list[Any]:
    """``first`` holds what it locked at ``step`` until ``second`` waits for it."""
    one, two = _Sent(first, step), _Sent(second)
    _against(one, two)
    return [one.answer, two.answer]


BOTH = pytest.mark.parametrize("leave_first", [True, False])


@real
class TestALeaveAtTheSameMoment:
    def left(self, table: Table, game_id: str) -> bool:
        row = PlayerRole.objects.get(game_id=game_id, user_id=table.ids[NEXT])
        assert (table.ids[NEXT] in seated(table)) is not row.has_left
        return row.has_left

    def together(
        self, table: Table, leave_first: bool, other: Callable[[], Any]
    ) -> tuple[Any, Any]:
        """What the leave and ``other`` were answered."""

        def leave() -> Any:
            return tap(table, NEXT, LEAVE)

        if leave_first:
            mine, theirs = beside(leave, other)
        else:
            theirs, mine = beside(other, leave, "FOR UPDATE")
        return mine, theirs

    @BOTH
    def test_as_the_last_vote_of_another(self, table: Table, leave_first: bool) -> None:
        game_id = the_vote(table)
        for seat in (OWNER, 3, 4):
            votes(table, game_id, seat)

        answers = self.together(
            table, leave_first, lambda: votes(table, game_id, OTHER)
        )

        assert answers == (DONE, 200)
        assert phase(game_id) == Phase.RESULTS
        assert table.lobby().status == Lobby.Status.FINISHED
        assert self.left(table, game_id)

    @BOTH
    def test_as_the_host_ends_the_stage(self, table: Table, leave_first: bool) -> None:
        game_id = the_vote(table)

        mine, theirs = self.together(table, leave_first, lambda: ends(table))

        assert (mine, theirs) == (DONE, None)
        assert phase(game_id) == Phase.RESULTS
        # One who leaves a game that is over leaves as from any end board.
        row = PlayerRole.objects.get(game_id=game_id, user_id=table.ids[NEXT])
        assert row.has_left is leave_first
        assert table.ids[NEXT] not in seated(table)

    @BOTH
    def test_as_their_own_last_vote(self, table: Table, leave_first: bool) -> None:
        """A vote already past the door when the leave commits still counts: they tapped
        before they left. So the leave going first may answer it 200."""
        game_id = the_vote(table)
        for seat in (OWNER, OTHER, 3, 4):
            votes(table, game_id, seat)

        mine, theirs = self.together(
            table, leave_first, lambda: votes(table, game_id, NEXT)
        )

        assert mine == DONE
        assert theirs in (200, 400, 403, 409)
        assert phase(game_id) == Phase.RESULTS
        assert table.ids[NEXT] not in seated(table)

    @BOTH
    def test_as_their_own_grace_timer(
        self, table: Table, told: Told, leave_first: bool
    ) -> None:
        game_id = the_vote(table)
        guest = table.ids[NEXT]
        game_presence.register_connection(game_id, guest, "phone")
        game_presence.unregister_connection(game_id, guest, "phone")
        game = Game.objects.get(id=game_id)
        PlayerRole.objects.filter(game=game, user_id=guest).update(
            disconnected_at=game.created_at.replace(year=2020)
        )

        answers = self.together(
            table, leave_first, lambda: game_presence._grace_expired(game_id, guest)
        )

        assert answers == (DONE, None)
        assert phase(game_id) == Phase.VOTING
        assert self.left(table, game_id)

    @BOTH
    def test_as_their_own_line_opens(self, table: Table, leave_first: bool) -> None:
        game_id = a_game(table)
        guest = table.ids[NEXT]

        mine, theirs = self.together(
            table,
            leave_first,
            lambda: game_presence.register_connection(game_id, guest, "phone"),
        )

        assert mine == DONE
        assert isinstance(theirs, game_presence.NoSeatError) is leave_first
        assert self.left(table, game_id)
        assert not SocketPresence.objects.filter(user_id=guest).exists()

    def test_as_a_second_copy_of_itself(self, table: Table, told: Told) -> None:
        game_id = a_game(table)
        told.sent.clear()

        answers = self.together(table, True, lambda: tap(table, NEXT, LEAVE))

        assert sorted(answers, key=str) == [DONE, NOT_THERE]
        assert told.kinds().count(("lobby", "player.left")) == 1
        assert self.left(table, game_id)

    @pytest.mark.parametrize("dealt_again", [False, True])
    def test_as_the_table_plays_again(self, table: Table, dealt_again: bool) -> None:
        """The game ends between the leave's first look and its lock on the game."""
        Lobby.objects.filter(code=table.code).update(
            settings={**table.lobby().settings, "deck": "auto"}
        )
        first = the_vote(table)

        def goes_on() -> None:
            ends(table)
            assert tap(table, OWNER, AGAIN) == DONE
            if dealt_again:
                assert tap(table, OWNER, START) == DEALT

        answer = just_before_the_game_is_locked(
            lambda: tap(table, NEXT, LEAVE), goes_on
        )

        assert answer == DONE
        assert table.ids[NEXT] not in seated(table)
        rows = PlayerRole.objects.filter(user_id=table.ids[NEXT])
        assert [row.has_left for row in rows.exclude(game_id=first)] == (
            [True] if dealt_again else []
        )
        assert rows.get(game_id=first).has_left is False

    def test_as_the_way_back(self, table: Table) -> None:
        game_id = a_game(table)

        answers = beside(
            lambda: tap(table, NEXT, LEAVE),
            lambda: tap(table, NEXT, JOIN),
            THE_SEAT_GOES,
        )

        assert answers == [DONE, DONE]
        assert not self.left(table, game_id)

    def test_a_late_first_copy_as_the_way_back(self, table: Table) -> None:
        game_id = a_game(table)
        old = {"joined_at": stay(table, NEXT)}
        assert tap(table, NEXT, LEAVE, old) == DONE

        answers = beside(
            lambda: tap(table, NEXT, JOIN), lambda: tap(table, NEXT, LEAVE, old)
        )

        assert answers == [DONE, NOT_THERE]
        assert not self.left(table, game_id)


@real
class TestTheWayBackAtTheSameMoment:
    def test_as_a_second_copy_of_itself(self, table: Table) -> None:
        a_game(table)
        assert tap(table, NEXT, LEAVE) == DONE

        def join() -> Any:
            return tap(table, NEXT, JOIN)

        assert beside(join, join) == [DONE, ALREADY]
        assert member(table, NEXT)

    def test_as_the_game_ends(self, table: Table) -> None:
        game_id = the_vote(table)
        assert tap(table, NEXT, LEAVE) == DONE

        answers = beside(lambda: tap(table, NEXT, JOIN), lambda: ends(table))

        assert answers == [DONE, None]
        assert phase(game_id) == Phase.RESULTS
        results = reverse("onuw:results", kwargs={"game_id": game_id})
        assert table.clients[NEXT].get(results).status_code == 200

    @pytest.mark.parametrize("then", ["over", "waiting", "dealt"])
    def test_as_the_game_has_just_ended(self, table: Table, then: str) -> None:
        Lobby.objects.filter(code=table.code).update(
            settings={**table.lobby().settings, "deck": "auto"}
        )
        the_vote(table)
        assert tap(table, NEXT, LEAVE) == DONE

        def goes_on() -> None:
            ends(table)
            if then != "over":
                assert tap(table, OWNER, AGAIN) == DONE
            if then == "dealt":
                assert tap(table, OWNER, START) == DEALT

        reply = just_before_the_game_is_locked(lambda: post(table, NEXT, JOIN), goes_on)

        if then == "waiting":
            assert reply.status_code == 200
            assert "game" not in reply.json()
        else:
            assert (reply.status_code, reply.json()["code"]) == CLOSED
        assert (table.ids[NEXT] in seated(table)) is (then == "waiting")
