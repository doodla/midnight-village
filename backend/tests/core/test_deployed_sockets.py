"""The socket leg of the check after each merge (`tool/deployed_sockets.py`), against
this server with its sockets served (Daphne, as live): a change to the deal, a
stage request, play again or what the lobby's socket says that would break the
check after a merge fails here first, on the pull request.
"""

import importlib.util
import json
import multiprocessing
from pathlib import Path
from unittest.mock import patch

from django.contrib.auth import get_user_model
from django.test import override_settings

import pytest
from channels.testing import ChannelsLiveServerTestCase

from apps.core import timers
from apps.core.models import Lobby
from apps.onuw.consumers import GameConsumer

TOOL = Path(__file__).resolve().parents[3] / "tool"


def loaded(name):
    spec = importlib.util.spec_from_file_location(name, TOOL / f"{name}.py")
    assert spec and spec.loader
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


deployed_check = loaded("deployed_check")
deployed_sockets = deployed_check.socket_leg()

pytestmark = [pytest.mark.integration]


# The live server's rules for lengths, not this suite's relaxed ones: the check's
# first run on the live server was refused a length the relaxed rules accept.
@override_settings(ONUW_ALLOW_UNTIMED_NIGHT=False)
class TheSocketLeg(ChannelsLiveServerTestCase):
    @classmethod
    def setUpClass(cls):
        # Daphne's test server expects to be forked, and only a forked one sees this
        # test's database: Python 3.14 starts children by forkserver on Linux.
        multiprocessing.set_start_method("fork", force=True)
        super().setUpClass()

    def test_this_server_holds_the_live_rules_for_lengths(self):
        made = deployed_check.call(
            "POST",
            f"{self.live_server_url}/api/auth/guest/",
            body={"display_name": "Rules"},
        )
        token = json.loads(made[2])["access"]
        table = deployed_check.call(
            "POST",
            f"{self.live_server_url}/api/lobbies/",
            body={"game_type": "onuw", "defaults": "v2"},
            token=token,
        )
        code = json.loads(table[2])["code"]

        status, _, raw = deployed_check.call(
            "PATCH",
            f"{self.live_server_url}/api/lobbies/{code}/",
            body={"settings": {"night_min_window_seconds": 0}},
            token=token,
        )

        assert status == 400, raw

    def test_a_deal_and_a_restart_are_heard_and_no_table_is_left(self):
        said = []

        deployed_check.deal_is_heard(self.live_server_url, say=said.append)

        heard = [line for line in said if "heard" in line]
        assert len(heard) == 4, said  # two listeners: the deal, then the restart
        assert Lobby.objects.count() == 0
        names = sorted(get_user_model().objects.values_list("display_name", flat=True))
        assert names == sorted(deployed_sockets.GUEST_NAMES)

    def test_the_latency_leg_times_every_kind_of_request_and_leaves_no_table(self):
        timings = deployed_check.beside("deployed_timing").Timings()

        deployed_check.deal_is_heard(
            self.live_server_url, say=lambda _: None, timings=timings
        )

        rows = {row["kind"]: row for row in timings.rows()}
        for kind in (
            "make a guest",
            "open a table",
            "join",
            "read the table",
            "where am I",
            "set a short game",
            "deal",
            "read the game",
            "play again",
            "leave",
        ):
            assert kind in rows, sorted(rows)
        # each read is repeated, over a connection kept open
        assert rows["read the table"]["count"] == deployed_check.REPEATS
        assert rows["read the table"]["median_ms"] is not None
        # this server says what each answer cost it, as the live one does
        assert rows["deal"]["server_total_median"] is not None
        assert rows["deal"]["connects"] >= 0
        assert len(timings.heard["game_started"]) == 2
        assert len(timings.heard["lobby_update (play again)"]) == 2
        assert "| deal |" in timings.table()
        assert Lobby.objects.count() == 0

    def test_with_nobody_playing_every_stage_ends_by_its_timer(self):
        said = []

        deployed_check.deal_is_heard(self.live_server_url, say=said.append, timers=True)

        stages = [line for line in said if "ended by itself" in line]
        assert len(stages) >= 4, said  # the look, the night, the talk, the vote
        assert len([line for line in said if "heard" in line]) == 4, said
        assert Lobby.objects.count() == 0

    def test_a_closed_game_socket_is_not_called_a_dead_timer(self):
        original = deployed_sockets.Listener.hear

        def closed(listener, wanted, within):
            if wanted({"type": "game_started"}):
                return original(listener, wanted, within)
            raise deployed_sockets.SocketFailed("the server closed the socket")

        deployed_sockets.Listener.hear = closed
        try:
            with pytest.raises(deployed_check.Failed, match=r"^the server closed"):
                deployed_check.deal_is_heard(
                    self.live_server_url, say=lambda _: None, timers=True
                )
        finally:
            deployed_sockets.Listener.hear = original

        assert Lobby.objects.count() == 0

    def test_a_listener_that_hears_nothing_fails_and_everyone_still_leaves(self):
        original = deployed_sockets.Listener.hear

        def deaf(listener, wanted, within):
            raise deployed_sockets.SocketFailed(
                "not heard within 5 s (heard instead: nothing)"
            )

        deployed_sockets.Listener.hear = deaf
        try:
            with pytest.raises(deployed_check.Failed, match="did not hear the deal"):
                deployed_check.deal_is_heard(self.live_server_url, say=lambda _: None)
        finally:
            deployed_sockets.Listener.hear = original

        # the abandoned game ended by its own short timers, and the guests left
        assert Lobby.objects.count() == 0


class ABrokenServer(ChannelsLiveServerTestCase):
    """A server broken before it is started (the fork takes the patch with it)."""

    __test__ = False
    broken: tuple[object, str, object]
    said: str

    @classmethod
    def setUpClass(cls):
        multiprocessing.set_start_method("fork", force=True)
        with patch.object(*cls.broken):
            super().setUpClass()

    def test_it_is_named_and_no_table_is_left(self):
        with pytest.raises(deployed_check.Failed, match=self.said) as failed:
            deployed_check.deal_is_heard(
                self.live_server_url, patience=5, say=lambda _: None, timers=True
            )
        assert ("did not end by itself" in str(failed.value)) is (
            "socket" not in self.said
        )
        assert Lobby.objects.count() == 0, "a table was left on the live server"


@override_settings(ONUW_ALLOW_UNTIMED_NIGHT=False)
class ATimerThatNeverFires(ABrokenServer):
    __test__ = True
    broken = (timers, "_thread_fire", lambda *_a, **_k: None)
    said = "of 5 s did not end by itself"


_schedule = timers.schedule
_dropped = multiprocessing.get_context("fork").Value("i", 0)


def _drops_the_first_look(key, delay_seconds, job, params=None):
    if job == "card_look" and not _dropped.value:
        _dropped.value = 1
        return None
    return _schedule(key, delay_seconds, job, params)


@override_settings(ONUW_ALLOW_UNTIMED_NIGHT=False)
class ATimerThatWasNeverMade(ABrokenServer):
    """The check's own first read has the server repair it: no proof that it works."""

    __test__ = True
    broken = (timers, "schedule", _drops_the_first_look)
    said = "timer was missing"


async def _says_nothing(_consumer, _event):
    return None


@override_settings(ONUW_ALLOW_UNTIMED_NIGHT=False)
class AGameSocketThatSaysNothing(ABrokenServer):
    __test__ = True
    broken = (GameConsumer, "own_view", _says_nothing)
    said = "game's socket did not say so"
