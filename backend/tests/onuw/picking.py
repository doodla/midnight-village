"""What the tests of a tapped, unconfirmed night card share: a table, the request a
phone sends, a close."""

from __future__ import annotations

from typing import Any

from tests.onuw.stages import staged
from tests.onuw.test_night_windows import Night
from tests.onuw.test_resend import send

CENTER = ["Villager", "Tanner", "Hunter"]
TABLE = {
    "wolf": "Werewolf",
    "seer": "Seer",
    "robber": "Robber",
    "trouble": "Troublemaker",
    "drunk": "Drunk",
    "sleeper": "Mason",
    "other": "Mason",
}


def with_doppelganger(copied: str) -> dict[str, str]:
    return {
        "dop": "Doppelganger",
        "card": copied,
        "wolf": "Werewolf",
        "sleeper": "Villager",
        "other": "Tanner",
    }


def center(index: int) -> dict[str, int]:
    return {"center_index": index}


def pick_body(night: Night, who: str, picks: Any, asked: Any = 1000, **more: Any):
    """A pick as ``who``'s phone builds it from its prompt now."""
    body = {
        "action_type": "pick",
        "picks": picks,
        "chosen": night.chosen(who),
        "asked": asked,
        **more,
    }
    return staged(night, body)


def pick(night: Night, who: str, picks: Any, asked: Any = 1000, **more: Any) -> Any:
    body = pick_body(night, who, picks, asked, **more)
    return send(night, who, "onuw:night-action", body)


def code(response: Any) -> tuple[int, str | None]:
    return response.status_code, response.data.get("code")


def close(night: Night, how: str) -> None:
    """The open window ends: the ``host`` moves it on, or its ``timer`` fires."""
    if how == "host":
        assert night.host_close_window().status_code == 200
    else:
        night.fire_timer(night.refresh().current_wave)
    night.refresh()
