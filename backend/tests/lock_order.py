"""The order in which each transaction really locks its rows, and the circles in it.

Two transactions that take two rows in opposite order end with Postgres stopping one:
"deadlock detected", a tap or a tidying up lost. ``recorded`` asks Postgres itself
(its own ``pgrowlocks`` extension, over a second connection) which rows are locked after
every statement, so a lock nobody wrote down is seen too: a cascade's deletes, an
update, a foreign key's check. Django leaves those checks to the commit; here they are
run just before it, where they show. A write outside a transaction is run in one of
its own. ``circles`` then names every two transactions that could stop each other.

It compares tables, not rows: it takes both transactions to be about one table of
players and the same person (a practice player's account is not a person's). Two are
kept apart, so what they lock next is no circle, when both first take one row (the
Lobby's or the Game's), or when one holds a table that is playing and the other a table
that is not. Not seen: three transactions in a ring, a row the transaction made itself,
a stronger lock on a row it has already rewritten, and two rows of ONE table locked in
opposite order.
"""

from __future__ import annotations

import sys
from collections.abc import Callable, Generator, Iterable
from contextlib import contextmanager
from itertools import combinations_with_replacement
from pathlib import Path
from typing import Any, NamedTuple
from unittest.mock import patch

from django.apps import apps
from django.db import DatabaseError, connection, transaction

from apps.core.practice import USERNAME_PREFIX

BACKEND = str(Path(__file__).resolve().parents[1]) + "/"
WRITES = ("INSERT", "UPDATE", "DELETE")
EXTENSION = "pgrowlocks"
# What stands around every request, query or after-commit effect and locks nothing.
AROUND = ("Middleware.__call__", "refuse_writes_from_frames")

KEY_SHARE, SHARE, NO_KEY_UPDATE, UPDATE = (
    "Key Share",
    "Share",
    "No Key Update",
    "Update",
)
# The lock modes of a row, weakest first, and what each waits for (PostgreSQL's
# "Conflicting Row-Level Locks").
WAITS_FOR = {
    KEY_SHARE: {UPDATE},
    SHARE: {NO_KEY_UPDATE, UPDATE},
    NO_KEY_UPDATE: {SHARE, NO_KEY_UPDATE, UPDATE},
    UPDATE: {KEY_SHARE, SHARE, NO_KEY_UPDATE, UPDATE},
}
STRENGTH = list(WAITS_FOR)

LOBBY, GAME, GAME_OVER = "core_lobby", "onuw_game", "onuw_game (over)"
USER = "core_user"
# One row for the whole table of players: whoever locks it first keeps the rest out.
ONE_ROW = {LOBBY, GAME, GAME_OVER}


class Lock(NamedTuple):
    """One row locked: ``step`` counts the transaction's statements."""

    step: int
    table: str
    row: str
    mode: str
    where: str
    playing: bool | None


class Locks(NamedTuple):
    """One transaction: the server function that ran it and its locks in order."""

    name: str
    taken: tuple[Lock, ...]


class Side(NamedTuple):
    """One transaction of a circle: it has ``first``, and waits for ``then``."""

    name: str
    first: Lock
    then: Lock
    held: dict[str, str]
    playing: set[bool | None]

    def __str__(self) -> str:
        return (
            f"  {self.name}\n"
            f"    {self.first.table} [{self.first.mode}] at {self.first.where}\n"
            f"    then {self.then.table} [{self.then.mode}] at {self.then.where}"
        )


class Circle(NamedTuple):
    """Two transactions, each waiting for what the other has."""

    one: Side
    other: Side

    def __str__(self) -> str:
        return (
            f"{self.one.then.where}: {self.one.first.table} and {self.one.then.table} "
            "are locked in opposite order. Fix: take them in the order of "
            "backend/apps/core/README.md, 'Lock order'.\n"
            f"{self.one}\n{self.other}"
        )


def _server_frames(root: str) -> list[tuple[str, str]]:
    """The functions of the files under ``root`` on the stack, innermost first, as
    (function, ``file:line``); what ran after a commit does not count what committed."""
    frames = []
    frame = sys._getframe(1)
    while frame is not None and frame.f_code.co_name != "run_and_clear_commit_hooks":
        path = frame.f_code.co_filename
        if path.startswith(root) and not frame.f_code.co_qualname.endswith(AROUND):
            place = f"{path.removeprefix(BACKEND)}:{frame.f_lineno}"
            frames.append((frame.f_code.co_qualname, place))
        frame = frame.f_back
    return frames


class Recorder:
    def __init__(self, watcher: Any, root: str) -> None:
        self.transactions: list[Locks] = []
        self.functions: set[str] = set()
        self._watcher = watcher
        self._root = root
        self._begin()
        # A game that is over is a row of its own kind: it never runs again. The table
        # it was played at may be playing the next one. So is a practice player's
        # account: nobody signs in as it, so it is never the person who taps.
        kind = {
            GAME: f"CASE WHEN phase = 'results' THEN '{GAME_OVER}' ELSE '{GAME}' END",
            USER: f"CASE WHEN starts_with(username, '{USERNAME_PREFIX}') "
            f"THEN '{USER} (practice)' ELSE '{USER}' END",
        }
        playing = {
            GAME: "NULLIF(phase <> 'results', false)",
            LOBBY: "status = 'in_game'",
        }
        models = apps.get_models(include_auto_created=True)
        self._question = " UNION ALL ".join(
            f"""
            SELECT {kind.get(name, repr(name))}, l.locked_row::text, unnest(l.modes),
                   {playing.get(name, "NULL::boolean")}
            FROM pgrowlocks('{name}') l JOIN {name} t ON t.ctid = l.locked_row
            """  # noqa: S608 (table names from the models)
            for name in sorted(model._meta.db_table for model in models)
        )

    def _begin(self) -> None:
        self._name: str | None = None
        self._step = 0
        self._held: dict[str, str] = {}
        self._taken: list[Lock] = []

    def look(self, rows: int = 0) -> None:
        """Note the rows this transaction holds now and did not before. ``rows``: how
        many the statement just run found; with none, its function locked nothing."""
        frames = _server_frames(self._root)
        if not frames:
            return
        if rows > 0:
            self.functions.add(frames[0][0])
        self._name = self._name or frames[-1][0]
        self._step += 1
        self._watcher.execute(self._question)
        for table, row, said, playing in self._watcher.fetchall():
            mode = said.removeprefix("For ")
            held = self._held.get(f"{table} {row}")
            if held is None or STRENGTH.index(mode) > STRENGTH.index(held):
                self._held[f"{table} {row}"] = mode
                self._taken.append(
                    Lock(self._step, table, row, mode, frames[0][1], playing)
                )

    def end(self) -> None:
        if self._name is not None and self._taken:
            self.transactions.append(Locks(self._name, tuple(self._taken)))
        self._begin()

    def statement(
        self, execute: Any, sql: str, params: Any, many: bool, ctx: Any
    ) -> Any:
        if connection.in_atomic_block:
            result = execute(sql, params, many, ctx)
            if " FOR " in sql or sql.lstrip().startswith(WRITES):
                self.look(ctx["cursor"].rowcount)
            return result
        if not sql.lstrip().startswith(WRITES):
            return execute(sql, params, many, ctx)
        with transaction.atomic():
            result = execute(sql, params, many, ctx)
            self.look(ctx["cursor"].rowcount)
        return result

    def commit(self, really: Callable[[], None]) -> None:
        with connection.connection.cursor() as cursor:
            cursor.execute("SET CONSTRAINTS ALL IMMEDIATE")
        self.look()
        self.end()
        really()

    def rollback(self, really: Callable[[], None]) -> None:
        self.end()
        really()


@contextmanager
def recorded(root: str = f"{BACKEND}apps/") -> Generator[Recorder]:
    """Record every transaction the code under ``root`` runs in this thread. For a test
    that commits (``django_db(transaction=True)``)."""
    watcher = connection.copy()
    try:
        with watcher.cursor() as cursor:
            try:
                cursor.execute(f"CREATE EXTENSION IF NOT EXISTS {EXTENSION}")
            except DatabaseError as error:
                raise RuntimeError(
                    f"This Postgres cannot add its {EXTENSION} extension, which shows "
                    "the locked rows. Fix: install the contrib package of its version "
                    "(postgresql-contrib) and run the tests as a superuser."
                ) from error
            recorder = Recorder(cursor, root)
            commit, rollback = connection._commit, connection._rollback
            with (
                connection.execute_wrapper(recorder.statement),
                patch.object(connection, "_commit", lambda: recorder.commit(commit)),
                patch.object(
                    connection, "_rollback", lambda: recorder.rollback(rollback)
                ),
            ):
                yield recorder
    finally:
        watcher.close()


def _sides(locks: Locks) -> list[Side]:
    """Every two locks of a transaction in the order taken (both orders if one
    statement took both), with the one-row locks it holds by the first."""
    out = []
    for first in locks.taken:
        before = [k for k in locks.taken if k.step < first.step or k is first]
        gates = [k for k in before if k.table in ONE_ROW]
        held = {k.table: k.mode for k in gates}
        playing = {k.playing for k in gates} - {None}
        for then in locks.taken:
            if then is first or then.step < first.step:
                continue
            if then.table != first.table or then.row == first.row:
                out.append(Side(locks.name, first, then, held, playing))
    return out


def _waits(one: Side, other: Side) -> bool:
    """``one`` waits for what ``other`` has."""
    return (
        one.then.table == other.first.table
        and other.first.mode in WAITS_FOR[one.then.mode]
    )


def _kept_apart(one: Side, other: Side) -> bool:
    """Both hold one row that only one of them can, or one found the table playing
    and the other found it not, each with the row that says so locked."""
    if one.playing and other.playing and one.playing != other.playing:
        return True
    return any(
        other.held.get(table) in WAITS_FOR[mode] for table, mode in one.held.items()
    )


def circles(transactions: Iterable[Locks]) -> list[Circle]:
    """Every two transactions (or one and its own copy) that each wait for what the
    other has, once for each pair of places."""
    known: dict[Any, Side] = {}
    for locks in transactions:
        for side in _sides(locks):
            what = [(k.table, k.mode, k.where) for k in (side.first, side.then)]
            known[side.name, *what, str(side.held), str(side.playing)] = side
    found: dict[Any, Circle] = {}
    for one, other in combinations_with_replacement(known.values(), 2):
        if _waits(one, other) and _waits(other, one) and not _kept_apart(one, other):
            places = frozenset(
                (s.name, s.first.where, s.then.where) for s in (one, other)
            )
            found.setdefault(places, Circle(one, other))
    return list(found.values())
