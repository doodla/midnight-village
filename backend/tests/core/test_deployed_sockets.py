"""The socket leg of the check after each merge (`tool/deployed_sockets.py`), against
this server with its sockets served (Daphne, as live): a change to the deal, a
stage request, play again or what the lobby's socket says that would break the
check after a merge fails here first, on the pull request.
"""

import importlib.util
import json
import multiprocessing
from pathlib import Path

from django.conf import settings
from django.contrib.auth import get_user_model
from django.test import override_settings

import pytest
from channels.testing import ChannelsLiveServerTestCase

from apps.core.models import Lobby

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
        rang = [line for line in said if "set over the game's socket rang" in line]
        assert len(rang) == 1, said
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

    def test_a_lost_clock_is_called_lost_before_a_beat_mends_it(self):
        assert deployed_sockets.UNMENDED < settings.ONUW_PRESENCE_HEARTBEAT_SECONDS

    def test_a_clock_set_over_the_games_socket_that_does_not_ring_fails(self):
        original = deployed_sockets.UNMENDED
        deployed_sockets.UNMENDED = 4.0  # gives up before its time
        try:
            with pytest.raises(deployed_check.Failed, match="did not ring"):
                deployed_check.deal_is_heard(self.live_server_url, say=lambda _: None)
        finally:
            deployed_sockets.UNMENDED = original
        assert Lobby.objects.count() == 0
