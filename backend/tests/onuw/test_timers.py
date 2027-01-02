"""
The durable timer table (apps/onuw/timers.py), whatever fires it.

Memory backend: real ``threading.Timer`` threads (``uses_timers``). Queue
backend: a fake sender records the ``{key, token}`` messages and the tests
deliver them by hand, as the Vercel subscriber would, including stale,
cancelled, duplicate, early and concurrent deliveries.
"""

import threading
import time
from datetime import timedelta
from typing import Any

from django.db import connections
from django.db.models.functions import Now

import pytest

from apps.core import timers
from apps.core.loop_calls import LoopEndedError
from apps.core.models import ScheduledTimer
from tests import timer_threads

pytestmark = pytest.mark.uses_timers

# A delay no test waits for: a timer that must be cancelled or replaced first.
FAR = 3600.0
# A timer this late is a bug, however loaded the machine.
LATE = 10.0
# Two readings of the clock (a thread's wait, the database's) may differ by this.
CLOCK_GRAIN = 0.002


def _db_clock():
    """The database's wall clock now (``clock_timestamp()``: not frozen at the
    start of the transaction, as ``now()`` is)."""
    with connections["default"].cursor() as cursor:
        cursor.execute("SELECT clock_timestamp()")
        (value,) = cursor.fetchone() or (None,)
        assert value is not None
        return value


@pytest.fixture(autouse=True)
def clean_registry():
    _clear_registry()
    yield
    _clear_registry()


def _clear_registry():
    with timers._lock:
        for t in timers._registry.values():
            t.cancel()
        timers._registry.clear()


@pytest.fixture
def ran():
    """A job that records each run; returns the list of recorded params."""
    calls: list[dict[str, Any]] = []
    timers.JOBS["test_record"] = lambda **params: calls.append(params)
    yield calls
    timers.JOBS.pop("test_record", None)
    timers.JOBS.pop("test_clock", None)


@pytest.fixture
def queue(settings):
    """The queue backend with a fake sender; yields the list of sent messages."""
    settings.ONUW_TIMER_BACKEND = "vercel_queue"
    sent: list[tuple[str, dict[str, Any], float]] = []
    previous = timers.set_queue_sender(
        lambda topic, payload, delay: sent.append((topic, payload, delay))
    )
    yield sent
    timers.set_queue_sender(previous)


# ── the table, with the memory backend ───────────────────────────────────────


@pytest.mark.django_db(transaction=True)
class TestMemoryBackend:
    """Real threads. A timer meant to fire is due at once or nearly; one meant
    to be cancelled or replaced is far off, so a slow machine cannot fire it
    before the test gets there. The tests wait for the threads themselves
    (``tests/timer_threads.py``), never a fixed time or the job's side effect:
    the job runs inside the claim's transaction, so its effect is visible
    before the row's deletion commits."""

    def test_a_scheduled_job_runs_after_the_delay_with_its_params(self, ran):
        fired_at: list[Any] = []

        def record_with_the_time(**params: Any) -> None:
            ran.append(params)
            fired_at.append(_db_clock())

        timers.JOBS["test_clock"] = record_with_the_time
        before = _db_clock()

        timers.schedule("game:1:test", 0.05, "test_clock", {"n": 1})
        timer_threads.settle("game:1:test")

        assert ran == [{"n": 1}]
        assert not ScheduledTimer.objects.filter(key="game:1:test").exists()
        # By the database clock: not before the delay, and not very late.
        waited = (fired_at[0] - before).total_seconds()
        assert 0.05 - CLOCK_GRAIN <= waited < LATE

    def test_cancel_prevents_the_job_and_removes_the_row(self, ran):
        timers.schedule("game:1:cancel", FAR, "test_record", {})
        assert timers.is_scheduled("game:1:cancel")
        thread = timer_threads.armed("game:1:cancel")

        timers.cancel("game:1:cancel")

        assert not timers.is_scheduled("game:1:cancel")
        assert not ScheduledTimer.objects.filter(key="game:1:cancel").exists()
        timer_threads.join(thread)  # it ended without running the job
        assert ran == []

    def test_cancel_all_for_game_leaves_other_games_alone(self, ran):
        timers.schedule("42:discussion", FAR, "test_record", {"who": "d"})
        timers.schedule("42:voting", FAR, "test_record", {"who": "v"})
        timers.schedule("99:other", 0.05, "test_record", {"who": "o"})
        threads = [timer_threads.armed(k) for k in ("42:discussion", "42:voting")]

        timers.cancel_all_for_game(42)

        for thread in threads:
            timer_threads.join(thread)
        timer_threads.settle("99:other")
        assert ran == [{"who": "o"}]
        assert list(ScheduledTimer.objects.values_list("key", flat=True)) == []

    def test_cancelling_a_key_that_does_not_exist_is_safe(self):
        timers.cancel("nonexistent:key")

    def test_rescheduling_replaces_the_timer_and_the_old_one_never_runs(self, ran):
        timers.schedule("game:1:phase", FAR, "test_record", {"which": "first"})
        first = timer_threads.armed("game:1:phase")
        timers.schedule("game:1:phase", 0.05, "test_record", {"which": "second"})

        timer_threads.join(first)
        timer_threads.settle("game:1:phase")

        assert ran == [{"which": "second"}]
        assert not ScheduledTimer.objects.filter(key="game:1:phase").exists()

    def test_threads_are_daemons(self, ran):
        timers.schedule("game:1:daemon", 5.0, "test_record", {})
        with timers._lock:
            assert timers._registry["game:1:daemon"].daemon is True

    def test_a_row_left_by_a_dead_process_is_not_scheduled_until_rearmed(self, ran):
        for key, due_in in (("game:1:orphan", FAR), ("game:1:overdue", -5)):
            ScheduledTimer.objects.create(
                key=key,
                token="abc",
                job="test_record",
                params={"key": key},
                due_at=Now() + timedelta(seconds=due_in),
            )
        assert not timers.is_scheduled("game:1:orphan")  # no thread here
        assert not timers.is_scheduled("game:1:overdue")

        assert timers.rearm_from_table() == 2
        assert timers.is_scheduled("game:1:orphan")
        timer_threads.settle("game:1:overdue")
        # Overdue: fired at once, row consumed; the other waits for its time.
        assert ran == [{"key": "game:1:overdue"}]
        assert list(ScheduledTimer.objects.values_list("key", flat=True)) == [
            "game:1:orphan"
        ]

    def test_an_unknown_job_is_refused_up_front(self):
        with pytest.raises(ValueError):
            timers.schedule("game:1:bad", 1, "no_such_job", {})
        assert not ScheduledTimer.objects.filter(key="game:1:bad").exists()


# ── firing semantics (any backend) ───────────────────────────────────────────


@pytest.mark.django_db(transaction=True)
class TestFiring:
    def _row(self, key="game:1:x", due_in=0.0, token="tok", **params):  # noqa: S107
        return ScheduledTimer.objects.create(
            key=key,
            token=token,
            job="test_record",
            params=params,
            due_at=Now() + timedelta(seconds=due_in),
        )

    def test_a_matching_due_token_runs_once_and_deletes_the_row(self, ran):
        self._row(n=1)

        first = timers.fire("game:1:x", "tok")
        second = timers.fire("game:1:x", "tok")  # a duplicate delivery

        assert first.status == "ran"
        assert second.status == "stale"
        assert ran == [{"n": 1}]
        assert not ScheduledTimer.objects.filter(key="game:1:x").exists()

    def test_a_stale_token_does_nothing_and_leaves_the_newer_timer(self, ran):
        self._row(token="new", n=2)

        result = timers.fire("game:1:x", "old")

        assert result.status == "stale"
        assert ran == []
        assert ScheduledTimer.objects.get(key="game:1:x").token == "new"

    def test_a_cancelled_key_does_nothing(self, ran):
        assert timers.fire("game:1:never", "tok").status == "stale"
        assert ran == []

    def test_an_early_delivery_is_reported_with_the_remaining_time_and_keeps_the_row(
        self, ran
    ):
        started = time.monotonic()
        self._row(due_in=30)

        result = timers.fire("game:1:x", "tok")

        # Both ends by the database clock: at most 30, less only by the time
        # that passed between the insert and the claim.
        elapsed = time.monotonic() - started
        assert result.status == "early"
        assert 30 - elapsed - 0.01 <= result.remaining <= 30
        assert ran == []
        assert ScheduledTimer.objects.filter(key="game:1:x").exists()

    def test_a_little_clock_skew_is_tolerated(self, ran):
        self._row(due_in=timers.CLOCK_SKEW_SECONDS - 0.5)

        assert timers.fire("game:1:x", "tok").status == "ran"

    def test_forcing_runs_a_timer_that_is_not_due_and_matches_any_token(self, ran):
        self._row(due_in=3600, n=3)

        assert timers.fire("game:1:x", None, force=True).status == "ran"
        assert ran == [{"n": 3}]

    def test_two_concurrent_claims_run_the_job_exactly_once(self, ran):
        self._row(n=4)
        barrier = threading.Barrier(2)
        results: list[str] = []

        def claim():
            try:
                barrier.wait(timeout=10)
                results.append(timers.fire("game:1:x", "tok").status)
            finally:
                connections.close_all()

        threads = [threading.Thread(target=claim) for _ in range(2)]
        for t in threads:
            t.start()
        for t in threads:
            t.join(timeout=30)

        assert sorted(results) == ["ran", "stale"]
        assert ran == [{"n": 4}]


# ── the queue backend with a fake sender ─────────────────────────────────────


@pytest.mark.django_db(transaction=True)
class TestQueueBackend:
    def test_schedule_stores_the_row_and_sends_one_delayed_message(self, queue, ran):
        timers.schedule("game:1:q", 30, "test_record", {"n": 5})

        row = ScheduledTimer.objects.get(key="game:1:q")
        assert queue == [("onuw-timers", {"key": "game:1:q", "token": row.token}, 30)]
        assert timers.is_scheduled("game:1:q")
        assert timers._registry == {}  # nothing stays in this process

    def test_the_message_runs_the_job_once_when_delivered_twice(self, queue, ran):
        timers.schedule("game:1:q", 0, "test_record", {"n": 5})
        payload = queue[0][1]

        first = timers.fire(payload["key"], payload["token"])
        again = timers.fire(payload["key"], payload["token"])

        assert (first.status, again.status) == ("ran", "stale")
        assert ran == [{"n": 5}]

    def test_rescheduling_makes_the_earlier_message_stale(self, queue, ran):
        timers.schedule("game:1:q", 0, "test_record", {"which": "first"})
        timers.schedule("game:1:q", 0, "test_record", {"which": "second"})
        first, second = (m[1] for m in queue)

        assert timers.fire(first["key"], first["token"]).status == "stale"
        assert timers.fire(second["key"], second["token"]).status == "ran"
        assert ran == [{"which": "second"}]

    def test_a_cancelled_timer_whose_message_still_arrives_does_nothing(
        self, queue, ran
    ):
        timers.schedule("game:1:q", 0, "test_record", {})
        payload = queue[0][1]

        timers.cancel("game:1:q")

        assert timers.fire(payload["key"], payload["token"]).status == "stale"
        assert ran == []

    def test_the_vercel_sender_rounds_the_delay_up_so_a_message_is_never_early(
        self, settings, monkeypatch
    ):
        """The real sender, with the library's client replaced."""
        import vercel.queue

        sent: list[tuple[str, dict[str, Any], int]] = []

        class Client:
            def __init__(self, token=None):
                pass

            async def send(self, topic, payload, delay=0, retention=None):
                sent.append((topic, payload, delay))

        monkeypatch.setattr(vercel.queue, "QueueClient", Client)
        settings.ONUW_TIMER_BACKEND = "vercel_queue"
        previous = timers.set_queue_sender(None)  # the real sender
        try:
            timers.send_message("game:1:q", "tok", 7.2)
            timers.send_message("game:1:q", "tok", 0.0)
        finally:
            timers.set_queue_sender(previous)

        assert sent == [
            ("onuw-timers", {"key": "game:1:q", "token": "tok"}, 8),
            ("onuw-timers", {"key": "game:1:q", "token": "tok"}, 0),
        ]


@pytest.mark.django_db(transaction=True)
class TestQueueBackendSafetyNets:
    def test_a_message_that_could_not_be_sent_is_kept_and_runs_here(
        self, settings, ran
    ):
        settings.ONUW_TIMER_BACKEND = "vercel_queue"

        def broken(topic, payload, delay):
            raise ConnectionError("queue down")

        previous = timers.set_queue_sender(broken)
        try:
            timers.schedule("game:1:q", 0.3, "test_record", {"n": 1})
        finally:
            timers.set_queue_sender(previous)

        row = ScheduledTimer.objects.get(key="game:1:q")
        assert row.published_at is None  # so any server's sweep sends it too
        ScheduledTimer.objects.update(
            scheduled_at=Now() - timedelta(seconds=timers.PUBLISH_GRACE_SECONDS + 1)
        )
        assert timers.is_scheduled("game:1:q")  # so nobody here makes another
        timer_threads.settle("game:1:q")
        assert ran == [{"n": 1}]
        assert not ScheduledTimer.objects.exists()

    def test_a_message_a_stopping_server_left_unsent_is_published_by_the_sweep(
        self, queue, ran
    ):
        def stopping(topic, payload, delay):
            raise LoopEndedError

        working = timers.set_queue_sender(stopping)
        try:
            with pytest.raises(LoopEndedError):
                timers.schedule("game:1:q", 60, "test_record", {})
        finally:
            timers.set_queue_sender(working)

        row = ScheduledTimer.objects.get(key="game:1:q")
        assert row.published_at is None
        ScheduledTimer.objects.update(
            scheduled_at=Now() - timedelta(seconds=timers.PUBLISH_GRACE_SECONDS + 1)
        )
        assert timers.sweep() == 1
        assert [payload["token"] for _topic, payload, _delay in queue] == [row.token]

    def test_a_row_long_past_due_whose_message_never_ran_is_not_scheduled(
        self, queue, ran
    ):
        timers.schedule("game:1:q", 5, "test_record", {})
        assert timers.is_scheduled("game:1:q")

        ScheduledTimer.objects.update(
            due_at=Now() - timedelta(seconds=timers.OVERDUE_AFTER_SECONDS + 5)
        )

        assert not timers.is_scheduled("game:1:q")


@pytest.mark.django_db(transaction=True)
class TestSeveralTimersAtOnce:
    """``schedule_all``: what ``schedule`` does for one, for several in one write."""

    def plans(self, *keys: str) -> list[timers.Plan]:
        return [
            timers.Plan(key, 30.0 + n, "test_record", {"n": n})
            for n, key in enumerate(keys)
        ]

    def test_each_is_stored_sent_and_marked_as_sent(self, queue, ran):
        before = _db_clock()
        timers.schedule_all(self.plans("game:1:a", "game:1:b"))
        after = _db_clock()

        rows = list(ScheduledTimer.objects.order_by("key"))
        assert [(row.key, row.job, row.params) for row in rows] == [
            ("game:1:a", "test_record", {"n": 0}),
            ("game:1:b", "test_record", {"n": 1}),
        ]
        assert [message[1:] for message in queue] == [
            ({"key": row.key, "token": row.token}, 30.0 + n)
            for n, row in enumerate(rows)
        ]
        assert rows[0].token != rows[1].token
        for n, row in enumerate(rows):
            assert before <= row.scheduled_at <= after
            assert row.due_at - row.scheduled_at == timedelta(seconds=30 + n)
            assert row.published_at is not None
            assert timers.is_scheduled(row.key)

    def test_a_key_already_scheduled_is_replaced(self, queue, ran):
        timers.schedule("game:1:a", 0, "test_record", {"which": "first"})
        timers.schedule_all([timers.Plan("game:1:a", 0, "test_record", {"n": 2})])
        first, second = (message[1] for message in queue)

        assert ScheduledTimer.objects.count() == 1
        assert timers.fire(first["key"], first["token"]).status == "stale"
        assert timers.fire(second["key"], second["token"]).status == "ran"
        assert ran == [{"n": 2}]

    def test_one_that_cannot_be_sent_is_kept_here_and_the_others_stand(
        self, queue, ran
    ):
        def broken_for_a(topic, payload, delay):
            if payload["key"] == "game:1:a":
                raise ConnectionError("queue down")

        working = timers.set_queue_sender(broken_for_a)
        try:
            timers.schedule_all(self.plans("game:1:a", "game:1:b"))
        finally:
            timers.set_queue_sender(working)

        published = dict(ScheduledTimer.objects.values_list("key", "published_at"))
        assert published.pop("game:1:b") is not None
        assert published == {"game:1:a": None}
        assert timer_threads.armed("game:1:a")

    def test_a_stopping_server_leaves_the_unsent_for_the_sweep(self, queue, ran):
        def stops_at_b(topic, payload, delay):
            if payload["key"] == "game:1:b":
                raise LoopEndedError

        working = timers.set_queue_sender(stops_at_b)
        try:
            with pytest.raises(LoopEndedError):
                timers.schedule_all(self.plans("game:1:a", "game:1:b", "game:1:c"))
        finally:
            timers.set_queue_sender(working)

        published = dict(ScheduledTimer.objects.values_list("key", "published_at"))
        assert published.pop("game:1:a") is not None
        assert published == {"game:1:b": None, "game:1:c": None}

    def test_an_unknown_job_stores_nothing(self, queue, ran):
        with pytest.raises(ValueError, match="no_such_job"):
            timers.schedule_all(
                [*self.plans("game:1:a"), timers.Plan("game:1:b", 1, "no_such_job", {})]
            )
        assert not ScheduledTimer.objects.exists()
        assert queue == []

    def test_nothing_to_schedule_asks_the_database_nothing(
        self, queue, django_assert_num_queries
    ):
        with django_assert_num_queries(0):
            timers.schedule_all([])

    def test_the_memory_backend_arms_a_thread_for_each(self, ran):
        timers.schedule_all(
            [timers.Plan(f"game:1:{n}", FAR, "test_record", {}) for n in range(2)]
        )
        assert timers.is_scheduled("game:1:0")
        assert timers.is_scheduled("game:1:1")
