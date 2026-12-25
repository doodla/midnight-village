"""No two at one table under one name (``apps.core.same_name``).

A join and a rename ask it, for a phone that says ``"names_apart": true``. A name is held
by a seat whose phone is here or on its way, and by a practice player; never by an empty
chair, nor by the caller's own seat.
"""

from __future__ import annotations

from datetime import timedelta
from typing import Any

from django.utils import timezone

import pytest

from apps.core import practice, presence
from apps.core.models import Lobby, LobbyMember, LobbySocket, User
from tests.onuw.test_lobby_rev_writers import Tables

pytestmark = pytest.mark.integration

APART = {"names_apart": True}
TAKEN = (409, "name_taken")
PEOPLE = ["ana", "ben", "cleo", "dev"]


@pytest.fixture
def table(db, django_capture_on_commit_callbacks) -> tuple[Tables, str]:
    """Ana's table with Ben; Cleo and Dev are not there."""
    t = Tables(django_capture_on_commit_callbacks, PEOPLE)
    for who, name in zip(PEOPLE, ["Ana", "Ben", "Cleo", "Dev"], strict=True):
        named(t, who, name)
    code = t.create("ana")
    t.call("ben", "post", t.url(code, "lobby-join"))
    t.sent.clear()
    return t, code


def named(t: Tables, who: str, name: str) -> None:
    User.objects.filter(pk=t.users[who].pk).update(display_name=name)


def answer(reply: Any) -> tuple[int, str | None]:
    return reply.status_code, reply.data.get("code") if reply.status_code > 299 else ""


def join(t: Tables, code: str, who: str, body: Any = APART) -> tuple[int, str | None]:
    return answer(t.call(who, "post", t.url(code, "lobby-join"), body))


def rename(t: Tables, code: str, who: str, name: str) -> tuple[int, str | None]:
    body = {"display_name": name, **APART}
    return answer(t.call(who, "post", t.url(code, "lobby-rename"), body))


def seat(t: Tables, who: str, **values: Any) -> None:
    LobbyMember.objects.filter(user=t.users[who]).update(**values)


def long_ago() -> Any:
    return timezone.now() - timedelta(seconds=presence.stale_seconds() + 1)


@pytest.mark.parametrize("name", ["Ben", "BEN", " bEn "])
def test_a_join_under_a_name_at_the_table_is_refused_and_told_to_nobody(
    table, name: str
) -> None:
    t, code = table
    named(t, "cleo", name)
    before = t.get(code)

    assert join(t, code, "cleo") == TAKEN

    assert t.get(code) == before
    assert t.sent == []
    named(t, "cleo", "Ben C")
    assert join(t, code, "cleo") == (200, "")


@pytest.mark.parametrize("body", [{}, {"names_apart": "yes"}, {"names_apart": False}])
def test_a_phone_that_does_not_say_the_word_sits_down_as_before(
    table, body: dict[str, Any]
) -> None:
    t, code = table
    named(t, "cleo", "Ben")

    assert join(t, code, "cleo", body) == (200, "")


def test_a_rename_to_a_name_at_the_table_is_refused(table) -> None:
    t, code = table
    before = t.get(code)

    assert rename(t, code, "ben", "ana") == TAKEN

    assert t.get(code) == before
    assert t.sent == []


def test_ones_own_name_is_never_taken(table) -> None:
    t, code = table

    assert rename(t, code, "ben", "Ben") == (200, "")
    assert rename(t, code, "ben", "BEN") == (200, "")


def test_an_empty_chair_keeps_nobody_out(table) -> None:
    t, code = table
    named(t, "cleo", "Ben")
    named(t, "dev", "Ben")

    seat(t, "ben", disconnected_at=timezone.now())
    assert join(t, code, "cleo") == (200, "")

    seat(t, "cleo", joined_at=long_ago())
    assert join(t, code, "dev") == (200, "")


def test_a_phone_with_an_open_line_holds_its_name_however_long_it_sat(table) -> None:
    t, code = table
    named(t, "cleo", "Ben")
    seat(t, "ben", joined_at=long_ago())
    now = timezone.now()
    LobbySocket.objects.create(
        lobby=Lobby.objects.get(code=code),
        user=t.users["ben"],
        channel_name="ben",
        connected_at=now,
        last_seen=now,
    )

    assert join(t, code, "cleo") == TAKEN


def test_who_comes_back_to_their_own_chair_is_never_kept_out(table) -> None:
    t, code = table
    keeps = {"keeps_nothing": True, **APART}
    User.objects.filter(pk__in=[t.users[who].pk for who in PEOPLE]).update(
        is_guest=True
    )
    named(t, "cleo", "Zoë")
    named(t, "dev", "Zoë")
    assert join(t, code, "cleo", keeps) == (200, "")
    seat(t, "cleo", disconnected_at=timezone.now())
    assert rename(t, code, "ben", "Zoë") == (200, "")

    assert join(t, code, "dev", keeps) == (200, "")
    assert LobbyMember.objects.filter(lobby__code=code).count() == 3


def test_a_practice_player_never_takes_the_name_of_a_person(table) -> None:
    t, code = table
    named(t, "ben", practice.NAMES[0])
    reply = t.call(
        "ana", "post", t.url(code, "lobby-practice"), {"on": True, "count": 1}
    )
    names = [p["user"]["display_name"] for p in reply.data["players"]]

    assert len(set(names)) == len(names) == 3


def test_the_second_of_two_who_sit_down_at_once_is_refused(table) -> None:
    t, code = table
    named(t, "cleo", "Zoë")
    named(t, "dev", "zoë")

    assert join(t, code, "cleo") == (200, "")
    assert join(t, code, "dev") == TAKEN


def test_a_seat_just_taken_over_holds_its_name_before_its_line_opens(table) -> None:
    t, code = table
    keeps = {"keeps_nothing": True, **APART}
    named(t, "cleo", "Zoë")
    assert join(t, code, "cleo", keeps) == (200, "")
    seat(t, "cleo", joined_at=long_ago(), disconnected_at=timezone.now())
    User.objects.filter(pk__in=[t.users["cleo"].pk, t.users["dev"].pk]).update(
        is_guest=True
    )
    named(t, "dev", "Zoë")
    assert join(t, code, "dev", keeps) == (200, "")
    assert not LobbyMember.objects.filter(user=t.users["cleo"]).exists()

    assert rename(t, code, "ben", "Zoë") == TAKEN


def test_a_practice_player_always_holds_its_name(table) -> None:
    t, code = table
    reply = t.call(
        "ana", "post", t.url(code, "lobby-practice"), {"on": True, "count": 1}
    )
    assert reply.status_code == 200, reply.data
    (robot,) = [p for p in reply.data["players"] if p.get("practice")]
    LobbyMember.objects.filter(user_id=robot["user"]["id"]).update(joined_at=long_ago())
    named(t, "cleo", robot["user"]["display_name"].upper())

    assert join(t, code, "cleo") == TAKEN
