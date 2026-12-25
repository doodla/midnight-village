"""A knock on the phone of the one friend the talk or the vote still waits for.

``POST /api/onuw/games/<id>/knock/`` with ``player_id`` and ``stage``: from someone who
is done, for the only name in ``progress.pending``. The table hears who is knocked,
never who knocked. All through the real API; the races on real threads and connections
(``test_lock_order._Sent``: the second one starts once the first holds the Game row, and
the first goes on once the second waits for it).
"""

from __future__ import annotations

import json
import re
from datetime import datetime, timedelta
from itertools import permutations
from typing import Any
from unittest.mock import patch

from django.db import connection, transaction
from django.test.utils import CaptureQueriesContext
from django.utils import timezone

import pytest
from rest_framework.test import APIClient

from apps.core.models import User
from apps.core.practice import USERNAME_PREFIX
from apps.onuw import game_presence
from apps.onuw.consumers import GameConsumer
from apps.onuw.engine.roles import ROLE_REGISTRY
from apps.onuw.models import Game, Phase, PlayerRole
from tests.contract.recorder import client_event
from tests.onuw.stages import current_stage, staged
from tests.onuw.test_lock_order import _against, _Sent
from tests.onuw.test_night_windows import Night
from tests.onuw.test_presence import connect, drop

pytestmark = [pytest.mark.integration, pytest.mark.django_db]

ROLES = {"ana": "Werewolf", "ben": "Seer", "cleo": "Robber", "dev": "Villager"}
TALK, VOTE = "talk", "vote"
STAGES = {TALK: Phase.DISCUSSION, VOTE: Phase.VOTING}
NEXT = {TALK: Phase.VOTING, VOTE: Phase.RESULTS}
GRACE = 30


@pytest.fixture(params=[TALK, VOTE])
def stage(request) -> str:
    name: str = request.param
    return name


def clock_at(moment: datetime) -> Any:
    """The server's clock held at ``moment``: a busy machine is no knock too late."""
    return patch("django.utils.timezone.now", return_value=moment)


def seated_at(make_night: Any, phase: str) -> Night:
    """Four phones in ``phase``, all connected, nobody done."""
    night: Night = make_night(ROLES, phase=phase, disconnect_grace_seconds=GRACE)
    for name in ROLES:
        connect(night, name)
    night.recorder.events.clear()
    return night


@pytest.fixture
def table(make_night, stage) -> Night:
    return seated_at(make_night, STAGES[stage])


def post(night: Night, who: str, what: str, body: Any) -> Any:
    client = APIClient()
    client.force_authenticate(user=night.users[who])
    with night.committed():
        return client.post(
            f"/api/onuw/games/{night.game.id}/{what}/",
            staged(night, body),
            format="json",
        )


def done(night: Night, *names: str) -> None:
    """Each is ready in the talk, or gives a vote (for no one) in the vote."""
    for name in names:
        if Game.objects.get(id=night.game.id).phase == Phase.DISCUSSION:
            reply = post(night, name, "ready", {"ready": True})
        else:
            reply = post(night, name, "vote", {"target_player_id": None, "lock": True})
        assert reply.status_code == 200, reply.data


def knock(night: Night, who: str, on: str, **body: Any) -> Any:
    return post(night, who, "knock", {"player_id": night.users[on].id, **body})


def all_but_dev(night: Night) -> None:
    done(night, "ana", "ben", "cleo")
    night.recorder.events.clear()


def knocked(night: Night) -> list[dict[str, Any]]:
    return night.broadcasts("knock")


def refused(reply: Any, status: int, code: str) -> None:
    assert (reply.status_code, reply.data.get("code")) == (status, code), reply.data


def last_knock_was(night: Night, on: str, seconds_ago: float) -> None:
    """The last knock on ``on`` happened ``seconds_ago`` seconds earlier than it did."""
    row = night.role_of(on)
    then = datetime.fromisoformat(row.asked["knocked"]) - timedelta(seconds=seconds_ago)
    row.asked["knocked"] = then.isoformat()
    row.save(update_fields=["asked"])


def test_the_last_one_is_knocked_and_the_table_hears_only_who(table) -> None:
    all_but_dev(table)

    reply = knock(table, "ben", "dev")

    assert (reply.status_code, reply.data) == (200, {"knocked": True})
    event = {"type": "knock", "player_id": table.users["dev"].id}
    assert table.recorder.events == [(f"game_{table.game.id}", event)]


def test_a_phone_is_sent_the_target_and_nothing_else() -> None:
    heard = client_event(
        GameConsumer, {"type": "knock", "player_id": 7, "by": 3}, user_id=3
    )

    assert heard == {"type": "knock", "player_id": 7}


def test_the_event_waits_for_the_commit(table) -> None:
    all_but_dev(table)
    client = APIClient()
    client.force_authenticate(user=table.users["ana"])
    body = staged(table, {"player_id": table.users["dev"].id})

    with table._capture_on_commit(execute=False) as waiting:
        client.post(f"/api/onuw/games/{table.game.id}/knock/", body, format="json")

    assert len(waiting) == 1
    assert knocked(table) == []


def test_everyone_who_is_done_is_answered_alike(table) -> None:
    all_but_dev(table)
    answers = []
    for who in ("ana", "ben", "cleo"):
        reply = knock(table, who, "dev")
        answers.append((reply.status_code, reply.data))
        last_knock_was(table, "dev", 5)

    assert answers == [(200, {"knocked": True})] * 3
    assert len({json.dumps(event) for event in knocked(table)}) == 1


def test_a_second_knock_within_5_s_is_not_sent_whoever_knocks(table) -> None:
    all_but_dev(table)
    first = timezone.now()
    with clock_at(first):
        knock(table, "ana", "dev")

    for who, after in (("ana", 0), ("ben", 0), ("cleo", 4.9)):
        with clock_at(first + timedelta(seconds=after)):
            assert knock(table, who, "dev").data == {"knocked": False}

    assert len(knocked(table)) == 1


def test_after_5_s_it_goes_out_again(table) -> None:
    all_but_dev(table)
    first = timezone.now()
    with clock_at(first):
        knock(table, "ana", "dev")

    with clock_at(first + timedelta(seconds=5)):
        assert knock(table, "ben", "dev").data == {"knocked": True}
    assert len(knocked(table)) == 2


def test_with_two_missing_nobody_is_knocked(table) -> None:
    done(table, "ana", "ben")

    for on in ("cleo", "dev"):
        assert knock(table, "ana", on).data == {"knocked": False}

    assert knocked(table) == []


def test_one_who_is_done_meanwhile_is_not_knocked(table) -> None:
    all_but_dev(table)

    reply = knock(table, "ana", "ben")

    assert (reply.status_code, reply.data) == (200, {"knocked": False})
    assert knocked(table) == []


def test_a_phone_that_is_away_is_knocked_once_it_is_back(table) -> None:
    drop(table, "dev")
    all_but_dev(table)

    assert knock(table, "ana", "dev").data == {"knocked": False}
    assert knocked(table) == []

    connect(table, "dev")
    assert knock(table, "ana", "dev").data == {"knocked": True}
    assert len(knocked(table)) == 1


def test_a_gone_seat_is_not_the_last_one(table) -> None:
    drop(table, "dev", seconds_ago=GRACE + 5)
    done(table, "ana", "ben")

    assert knock(table, "ana", "dev").data == {"knocked": False}
    assert knock(table, "ana", "cleo").data == {"knocked": True}
    assert [e["player_id"] for e in knocked(table)] == [table.users["cleo"].id]


def test_only_someone_who_is_done_may_knock(table) -> None:
    done(table, "ana", "ben")

    refused(knock(table, "cleo", "dev"), 409, "not_ready")
    assert knocked(table) == []


def test_nobody_knocks_on_themselves(table) -> None:
    all_but_dev(table)

    refused(knock(table, "ana", "ana"), 400, "bad_request")
    refused(knock(table, "dev", "dev"), 400, "bad_request")


def test_someone_who_does_not_play_here_is_not_knocked(table) -> None:
    all_but_dev(table)
    other = User.objects.create_user(username="elsewhere")

    for player_id in (other.id, 0, -1, 10**30):
        reply = post(table, "ana", "knock", {"player_id": player_id})
        refused(reply, 400, "bad_request")
    assert knocked(table) == []


def test_a_practice_player_is_never_knocked_nor_waited_for(table) -> None:
    User.objects.filter(id=table.users["cleo"].id).update(
        username=f"{USERNAME_PREFIX}cleo"
    )
    done(table, "ana", "ben")

    refused(knock(table, "ana", "cleo"), 400, "bad_request")
    assert knock(table, "ana", "dev").data == {"knocked": True}


@pytest.mark.parametrize("player_id", [None, "1", True, 1.0, [1], {}])
def test_a_player_id_that_is_no_whole_number_is_refused(table, player_id) -> None:
    all_but_dev(table)

    reply = post(table, "ana", "knock", {"player_id": player_id})

    refused(reply, 400, "bad_request")


def test_a_body_with_a_part_missing_is_refused(table) -> None:
    all_but_dev(table)

    refused(post(table, "ana", "knock", {}), 400, "bad_request")
    refused(post(table, "ana", "knock", [1]), 400, "bad_request")
    refused(knock(table, "ana", "dev", stage=None), 400, "bad_request")


def test_a_stranger_and_an_unknown_game(table) -> None:
    all_but_dev(table)
    client = APIClient()
    client.force_authenticate(user=User.objects.create_user(username="stranger"))
    body = staged(table, {"player_id": table.users["dev"].id})

    here = client.post(f"/api/onuw/games/{table.game.id}/knock/", body, format="json")
    nowhere = "00000000-0000-0000-0000-000000000000"
    there = client.post(f"/api/onuw/games/{nowhere}/knock/", body, format="json")

    assert (here.status_code, there.status_code) == (403, 404)
    assert there.json() == {"detail": "Game not found."}
    assert knocked(table) == []


@pytest.mark.parametrize("phase", [Phase.NIGHT, Phase.RESULTS])
def test_outside_the_talk_and_the_vote_there_is_no_knock(make_night, phase) -> None:
    night = make_night(ROLES, phase=phase, wave=2 if phase == Phase.NIGHT else 0)
    token = current_stage(night.game.id) or f"vote.{night.game.id.hex[:12]}"

    refused(knock(night, "ana", "dev", stage=token), 409, "wrong_stage")


def test_a_knock_for_the_talk_that_is_over_is_refused(make_night) -> None:
    night = seated_at(make_night, Phase.DISCUSSION)
    talk = current_stage(night.game.id)
    done(night, *ROLES)
    assert night.refresh().phase == Phase.VOTING
    done(night, "ana", "ben", "cleo")

    refused(knock(night, "ana", "dev", stage=talk), 409, "wrong_stage")
    assert knocked(night) == []


def test_it_changes_nothing_but_the_moment_kept_on_the_target(table) -> None:
    all_but_dev(table)
    kept = {
        "ready": ["talk.x", 5],
        "vote": ["vote.x", 6],
        "gone": "a",
        "read": "b",
        "left": ["c", "d"],
    }
    PlayerRole.objects.filter(pk=table.role_of("dev").pk).update(asked=kept)

    def stored() -> tuple[Any, dict[int, Any], int]:
        rows = {row["user_id"]: row for row in PlayerRole.objects.values()}
        return list(Game.objects.values()), rows, len(table.scheduled)

    before = stored()
    assert knock(table, "ana", "dev").data == {"knocked": True}
    after = stored()

    entries = after[1][table.users["dev"].id]["asked"]
    assert datetime.fromisoformat(entries.pop("knocked")) <= timezone.now()
    assert entries == kept
    assert after == before


def test_a_later_tap_of_the_target_keeps_the_moment(make_night) -> None:
    night = seated_at(make_night, Phase.DISCUSSION)
    all_but_dev(night)
    first = timezone.now()
    with clock_at(first):
        knock(night, "ana", "dev")
    post(night, "ana", "ready", {"ready": False})
    post(night, "dev", "ready", {"ready": True, "asked": 1})
    post(night, "dev", "ready", {"ready": False, "asked": 2})
    done(night, "ana")

    assert night.role_of("dev").asked["ready"] == [current_stage(night.game.id), 2]
    with clock_at(first):
        assert knock(night, "ben", "dev").data == {"knocked": False}


def test_no_page_tells_of_a_knock(table) -> None:
    all_but_dev(table)

    def pages() -> list[Any]:
        out = []
        for name in ROLES:
            table.client.force_authenticate(user=table.users[name])
            for page in ("me", "players"):
                url = f"/api/onuw/games/{table.game.id}/{page}/"
                out.append(table.client.get(url).json())
        return out

    with patch("django.utils.timezone.now", return_value=timezone.now()):
        before = pages()
        assert knock(table, "ana", "dev").data == {"knocked": True}
        assert pages() == before


def test_the_results_do_not_tell_of_a_knock(make_night) -> None:
    night = seated_at(make_night, Phase.VOTING)
    all_but_dev(night)
    assert knock(night, "ana", "dev").data == {"knocked": True}
    done(night, "dev")
    assert night.refresh().phase == Phase.RESULTS

    for name in ROLES:
        night.client.force_authenticate(user=night.users[name])
        for page in ("results", "me"):
            reply = night.client.get(f"/api/onuw/games/{night.game.id}/{page}/")
            assert reply.status_code == 200
            assert "knock" not in reply.content.decode()


def _steps(asked: CaptureQueriesContext) -> list[str]:
    """The statements, without the moments and the savepoints' names."""
    bare = [
        re.sub(r"'[^']*\d{4}-\d\d-\d\d[^']*'", "t", query["sql"])
        for query in asked.captured_queries
    ]
    return [re.sub(r'"s\d+_x\d+"', "s", sql) for sql in bare]


@pytest.mark.parametrize("missing", ["one", "two"])
def test_every_pair_of_cards_is_answered_in_the_same_steps(table, missing) -> None:
    done(table, "ana", "ben", *(["cleo"] if missing == "one" else []))
    seen: dict[str, tuple[str, str]] = {}
    for pair in [*permutations(ROLE_REGISTRY, 2), *((r, r) for r in ROLE_REGISTRY)]:
        with transaction.atomic():
            for name, card in zip(("ana", "dev"), pair, strict=True):
                PlayerRole.objects.filter(pk=table.role_of(name).pk).update(
                    original_role=card, current_role=card
                )
            table.recorder.events.clear()
            with CaptureQueriesContext(connection) as asked:
                reply = knock(table, "ana", "dev")
            told = [reply.status_code, reply.data, table.recorder.events]
            seen[json.dumps([told, _steps(asked)])] = pair
            transaction.set_rollback(True)

    assert reply.data == {"knocked": missing == "one"}
    assert len(seen) == 1, seen


LOCK = "FOR UPDATE"


@pytest.mark.django_db(transaction=True)
def test_two_knocks_at_the_same_moment_are_one(table) -> None:
    all_but_dev(table)
    first = _Sent(lambda: knock(table, "ana", "dev"), LOCK)
    second = _Sent(lambda: knock(table, "ben", "dev"))

    _against(first, second)

    assert first.answer.data == {"knocked": True}
    assert (second.answer.status_code, second.answer.data) == (200, {"knocked": False})
    assert len(knocked(table)) == 1


@pytest.mark.django_db(transaction=True)
def test_a_knock_that_waited_for_the_targets_last_tap_is_not_sent(table, stage) -> None:
    all_but_dev(table)
    token = current_stage(table.game.id)
    tap = _Sent(lambda: done(table, "dev"), LOCK)
    late = _Sent(lambda: knock(table, "ana", "dev", stage=token))

    _against(tap, late)

    assert tap.answer is None, tap.answer
    refused(late.answer, 409, "wrong_stage")
    assert knocked(table) == []
    assert table.refresh().phase == NEXT[stage]


@pytest.mark.django_db(transaction=True)
def test_a_knock_just_before_the_targets_last_tap_is_sent_once(table, stage) -> None:
    all_but_dev(table)
    first = _Sent(lambda: knock(table, "ana", "dev"), LOCK)
    tap = _Sent(lambda: done(table, "dev"))

    _against(first, tap)

    assert first.answer.data == {"knocked": True}
    assert tap.answer is None, tap.answer
    assert len(knocked(table)) == 1
    assert table.refresh().phase == NEXT[stage]


@pytest.mark.django_db(transaction=True)
def test_a_note_written_beside_a_knock_is_not_lost(table) -> None:
    """The presence notes on ``asked`` hold the player's row alone, not the Game's."""
    all_but_dev(table)

    def note() -> None:
        with transaction.atomic():
            PlayerRole.objects.filter(pk=table.role_of("dev").pk).update(
                asked=game_presence._asked_with({"gone": "a"})
            )

    noted = _Sent(note, "UPDATE")
    beside = _Sent(lambda: knock(table, "ana", "dev"))

    _against(noted, beside)

    assert (noted.answer, beside.answer.data) == (None, {"knocked": True})
    asked = table.role_of("dev").asked
    assert asked["gone"] == "a"
    assert "knocked" in asked
