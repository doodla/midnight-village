"""The phone's count can be correct even when it gave the wrong vote."""

import asyncio
import json
import sys
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest import mock

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / "tool" / "phone_frames"))
import checks
import moments
import script

APP = "http://127.0.0.1:8000"
GAME = "11223344-5566-7788-9900-aabbccddeeff"
VOTE = "guest Seer: 09 Vote for"
SEATS = (10, 7, 3, 1)


def fixture():
    bots = SimpleNamespace(
        api="http://127.0.0.1:8001/api",
        players={"Ada": (7, {}), "Bea": (1, {}), "Cal": (3, {})},
        call=mock.AsyncMock(),
    )
    return SimpleNamespace(
        bots=bots, names=list(bots.players), seen={"game": GAME}, me={"id": 10}
    )


def state(phase="voting", *, done=None, target=1):
    return {
        "game_id": GAME,
        "phase": phase,
        "current_wave": 0,
        "players": [{"user_id": i, "ready": i == done} for i in SEATS],
        "vote_locked": {str(i): i == done for i in SEATS},
        "vote_no_one": {"10": False},
        "votes": {"10": target},
        "night_actions_log": ["private oracle data"],
    }


def reply(data):
    return SimpleNamespace(status_code=200, json=lambda: data)


class Stored(unittest.TestCase):
    def test_every_host_guest_and_rematch_uses_the_active_table(self):
        class Notes(script._Names):
            async def tap(self, name, *_a, table=None, **_k):
                if checks.count_action(name) or checks.vote_pick(name):
                    self.found.append(table)

            def _note(self, name, kind):
                pass

        with script.keys_only():
            for seats in script.TABLES.values():
                table, notes = script._NoTable(), Notes("host")
                asyncio.run(script.host_leg(notes, table, seats, len(seats.games)))
                self.assertEqual(notes.found, [table] * (4 * len(seats.games)))
                if seats.guest:
                    table, notes = script._NoTable(), Notes("guest", film=True)
                    asyncio.run(script.guest_leg(notes, table, seats))
                    self.assertEqual(notes.found, [table] * 4)

    def check(self, name, data, *, after=True):
        table = fixture()
        table.bots.call.return_value = reply(data)
        asyncio.run(checks.check_stored(name, table, APP, after=after))
        table.bots.call.assert_awaited_once_with(
            "GET", f"/onuw/games/{GAME}/debug-state/", "Bea"
        )

    def test_ready_belongs_to_this_phone_at_this_stage(self):
        for name, phase in (
            ("g1 Drunk: 04 Ready", "night"),
            ("g2 Drunk: 08 Ready to vote", "discussion"),
        ):
            self.check(name, state(phase), after=False)
            self.check(name, state(phase, done=10))
            for seat in (None, 7):
                with self.assertRaises(moments.Lost):
                    self.check(name, state(phase, done=seat))
            with self.assertRaises(moments.Lost):
                self.check(name, state(phase, done=10), after=False)
            with self.assertRaises(moments.Lost):
                self.check(name, state("voting", done=10))
        with self.assertRaises(moments.Lost):
            self.check("04 Ready", dict(state("night", done=10), current_wave=1))

    def test_only_the_expected_lock_on_this_game_counts(self):
        self.check(VOTE, state(target=None), after=False)  # pick still in flight
        self.check(VOTE, state(), after=False)
        self.check(VOTE, state(done=10))
        with self.assertRaises(moments.Lost):
            self.check(VOTE, state(done=10), after=False)  # idempotent resend
        for bad in (
            state(),  # only a pick
            state(done=1),  # the count belongs to someone else
            state(done=10, target=3),
            state(done=10, target=True),  # bool compares equal to Bea's id
            state(done=10, target=None),
            dict(state(done=10), vote_no_one={"10": True}),
            dict(state(done=10), game_id="previous"),
            dict(state(done=10), votes={}),
        ):
            with self.assertRaises(moments.Lost):
                self.check(VOTE, bad)

    def test_missing_or_rejected_picks_cannot_hide_behind_a_valid_lock(self):
        name = "guest: 09 pick Bea"
        self.check(name, state(target=None), after=False)
        self.check(name, state())
        with self.assertRaises(moments.Lost):
            self.check(name, state(), after=False)
        for bad in [state(target=None), state(target=3), state(done=10)]:
            with self.assertRaises(moments.Lost):
                self.check(name, bad)

    def test_only_unanswered_picks_can_be_overtaken(self):
        table = fixture()
        table.bots.call.return_value = reply(state(target=None))
        pending = {"kind": "vote", "lock": False, "status": None, "reply_ms": None}

        def pick(action):
            return asyncio.run(
                checks.check_stored(
                    "09 pick Bea", table, APP, after=True, tap={"actions": [action]}
                )
            )

        self.assertIsNone(pick(pending))
        for change in [
            {"lock": True},
            {"kind": "ready"},
            {"status": 409},
            {"reply_ms": 25},
        ]:
            with self.assertRaises(moments.Lost):
                pick(pending | change)
        table.bots.call.return_value = reply(state(target=3))
        with self.assertRaises(moments.Lost):
            pick(pending)

    def test_no_remote_reads_or_private_error_text(self):
        table = fixture()
        table.bots.call.side_effect = OSError("private oracle data")
        for app in ("https://example.org", APP):
            with self.assertRaises(moments.Lost) as error:
                asyncio.run(checks.check_stored(VOTE, table, app, after=False))
            self.assertNotIn("private", str(error.exception))
        table.bots.api = "http://localhost.example.org/api"
        with self.assertRaises(moments.Lost):
            asyncio.run(checks.check_stored(VOTE, table, APP, after=False))
        self.assertEqual(table.bots.call.await_count, 1)

    def test_a_new_deal_between_the_two_reads_cannot_pass(self):
        table = fixture()
        table.bots.call.return_value = reply(state())
        key = asyncio.run(checks.check_stored(VOTE, table, APP, after=False))
        table.seen["game"] = GAME.replace("1122", "3322")
        data = dict(state(done=10), game_id=table.seen["game"])
        table.bots.call.return_value = reply(data)
        with self.assertRaises(moments.Lost):
            asyncio.run(checks.check_stored(VOTE, table, APP, after=True, key=key))

    def test_last_selected_tap_needs_proof_before_the_plan_finishes(self):
        for target, expected in ((3, moments.Lost), (1, moments.Enough)):
            table = fixture()
            table.bots.call.side_effect = [
                reply(state()),
                reply(state(done=10, target=target)),
            ]
            phone = mock.AsyncMock(
                film=None,
                width=390,
                shots=[],
                socket_actions=None,
                requests=[("/api/onuw/games/g/vote/", "POST", 1.02, None, None, True)],
            )
            phone.now.side_effect = [980, 1800]
            phone.base.return_value = "screenshot"
            phone.origin.return_value = 0
            phone.page.evaluate.return_value = [
                ["pointerdown", 1000],
                ["pointerup", 1070],
            ]
            box = {"label": "Vote", "x": 1, "y": 2, "w": 3, "h": 4}
            word = "1 of 4 voted"
            boxes = {VOTE: box, "_expect": {VOTE: {"answer": {"word": word}}}}
            plan = moments.Plan([VOTE], VOTE)
            run = moments.Run(SimpleNamespace(app=APP), phone, None, boxes, True, plan)
            run.quiet = mock.AsyncMock()
            run.check = mock.AsyncMock()
            run._steps = mock.Mock(return_value=[])
            with (
                mock.patch.object(asyncio, "sleep", mock.AsyncMock()),
                mock.patch.object(
                    checks, "tap_answer", return_value={"count_checked": True}
                ),
                self.assertRaises(expected),
            ):
                asyncio.run(run.tap(VOTE, "Vote", [word], table=table))
            self.assertEqual(table.bots.call.await_count, 2)
            if expected is moments.Lost:
                self.assertFalse(run.moments)
                continue
            tap = run.moments[0]["tap"]
            self.assertIs(tap["stored_checked"], True)
            self.assertIsNone(tap["server_ms"])  # the reply was lost
            for secret in (GAME, "private", "votes", "target", "debug-state"):
                self.assertNotIn(secret, json.dumps(run.moments))
