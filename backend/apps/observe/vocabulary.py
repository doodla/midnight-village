"""The only words a kept summary may hold: a closed list for every part of a label.

A label is built by the phone from the app's own names (``field_summary.dart``):

* a kind of tap: ``<screen> <tap|hold> <control>[ <METHOD> <path>]``
  (``talk tap main_button POST /api/onuw/games/·/ready/``);
* a screen change: ``<screen> > <screen> (<cause>)``, the cause ``tap``, ``none`` or
  ``socket <event>`` (``talk > vote (socket phase_change)``);
* a screen (frames, gaps between pictures): ``<screen>``;
* a declared change of screen (gaps between pictures): its name (``vote_opens``), the
  stage of the game that arrives, the same whoever plays and whatever they were dealt;
* a request or a cold start: ``<METHOD> <path>``.

Each part must be one of the words below, and a path must be one of this server's own
routes with every id or code as ``·``: a word the server has no route for (a join code,
a name, anything made up) makes the label fail, and its entry is dropped. So nothing a
person typed or was dealt can be kept, whatever a phone sends.

The lists are the app's (``frontend``'s tests check each against these, so a new screen,
control or socket event is added on both sides at once): ``SCREENS`` are ``AppScreen``'s
names and ``HomeGate``'s own places, ``CHANGES`` every ``PhaseChange``'s name, ``CONTROLS`` ``control_kind.dart``'s kinds,
``SOCKET_EVENTS`` every event type the server sends (``tests/observe`` checks the
recorded socket samples against it).
"""

from __future__ import annotations

import functools
import re

from django.urls import Resolver404, get_resolver, resolve
from django.urls.resolvers import URLPattern, URLResolver

SCREENS = frozenset(
    {
        # AppScreen (frontend/lib/features/game/domain/screen_table.dart)
        "join",
        "table",
        "deck",
        "yourCard",
        "nightBoard",
        "talk",
        "vote",
        "end",
        # HomeGate's own places, and the recorder's first
        "opening",
        "elsewhere",
        "door",
    }
)
CHANGES = frozenset(
    {
        "crossfade",
        "nightfall",
        "card_lands",
        "night_falls",
        "onto_board",
        "dawn",
        "vote_opens",
        "vote_ends",
        "board_lands",
        "play_again",
    }
)
CONTROLS = frozenset(
    {
        "main_button",
        "second_button",
        "text_action",
        "icon_action",
        "scrap",
        "preset",
        "player_row",
        "vote_slip",
        "card",
        "role_card",
        "deck_pile",
        "stepper",
        "hold",
        "text_field",
        "sound",
        "horn",
        # The soundboard's pictures: what nobody taps goes.
        "sound_gasp",
        "sound_boo",
        "sound_crickets",
        "sound_drum",
        "sound_cat",
        "sound_clock",
        "sound_door",
        "sound_howl",
        "other",
    }
)
SOCKET_EVENTS = frozenset(
    {
        "again_mark",
        "error",
        "game_results",
        "game_started",
        "host_changed",
        "knock",
        "lobby_update",
        "night_window",
        "phase_change",
        "play_again",
        "player_joined",
        "player_left",
        "player_presence",
        "progress",
        "vote_reveal",
        # a player's own view as a stage opens, and the heartbeat's frame
        # (which the phone swallows: it never names it, but the server sends it)
        "me",
        "beat",
        "actions",
        "action_reply",
        # the recorder's word for a message with no type it knows
        "message",
    }
)
# The taps whose loss a phone counts (``PlayerTap``, frontend/lib/core/perf/perf.dart).
LOST_TAPS = frozenset({"ack", "choose", "ready", "vote"})
# What the diary may say of a table's choices (``diary.py``): how its deck is made, the
# cards that can be in it, and its lengths.
DECK_WORDS = frozenset({"auto", "custom", "simple", "classic", "chaos"})
ROLES = frozenset(
    {
        "Doppelganger",
        "Drunk",
        "Hunter",
        "Insomniac",
        "Mason",
        "Minion",
        "Robber",
        "Seer",
        "Tanner",
        "Troublemaker",
        "Villager",
        "Werewolf",
    }
)
LENGTHS = frozenset(
    {
        "night_wave_seconds",
        "night_extra_seconds",
        "night_min_window_seconds",
        "night_doppelganger_window_seconds",
        "discussion_seconds",
        "voting_seconds",
        "disconnect_grace_seconds",
        "card_look_seconds",
        "host_handover_seconds",
    }
)
# An error the app itself did not catch: where it broke (the part of Flutter that said
# so; ``async``, code nobody waited for) and what kind it was, by its class
# (``request``: a failed request nobody waited for). Never its
# text (``PerfRecorder.broke``, frontend/lib/core/perf/perf.dart).
ERROR_WHERE = frozenset(
    {"widgets", "rendering", "gestures", "scheduler", "async", "other"}
)
ERROR_WHAT = frozenset(
    {
        "type",
        "range",
        "state",
        "format",
        "unsupported",
        "request",
        "flutter",
        "other",
    }
)
METHODS = frozenset({"GET", "POST", "PUT", "PATCH", "DELETE"})
# What the server counts of itself (``counts.add``): a game's lazy repair failed, a
# request was answered 500, a timer's message or a socket died of an
# error of ours.
SERVER_COUNTS = frozenset(
    {"repair_failed", "request_failed", "socket_failed", "timer_failed"}
)
HIDDEN = "·"

_TAP = re.compile(
    r"^(?P<screen>\w+) (?:tap|hold) (?P<control>\w+)"
    r"(?: (?P<method>[A-Z]+) (?P<path>/\S+))?$"
)
_CHANGE = re.compile(r"^(?P<from>\w+) > (?P<to>\w+) \((?P<cause>[a-z_ ]+)\)$")
_REQUEST = re.compile(r"^(?P<method>[A-Z]+) (?P<path>/\S+)$")


@functools.cache
def route_words() -> frozenset[str]:
    """Every fixed word of this server's routes under ``api/`` (not the admin's)."""
    words: set[str] = set()

    def walk(patterns: list, prefix: str) -> None:
        for entry in patterns:
            route = prefix + str(entry.pattern)
            if isinstance(entry, URLResolver):
                walk(entry.url_patterns, route)
            elif isinstance(entry, URLPattern) and route.startswith("api/"):
                words.update(
                    part for part in route.split("/") if part and "<" not in part
                )

    walk(get_resolver().url_patterns, "")
    return frozenset(words)


def _route(path: str) -> bool:
    """``path`` is one of this server's routes with its ids and codes as ``·``."""
    parts = path.split("/")
    if len(path) > 120 or parts[0] or parts[-1] or not path.startswith("/api/"):
        return False
    words = route_words()
    if any(part not in words and part != HIDDEN for part in parts[1:-1]):
        return False
    # What a hidden part stood for: a word, a number or a uuid (whatever the route's
    # converter takes).
    for stand_in in ("x", "1", "8f14e45f-ceea-467a-9b36-5b2ba8d5b3a1"):
        try:
            resolve(path.replace(HIDDEN, stand_in))
        except Resolver404:
            continue
        return True
    return False


def _request(method: str | None, path: str | None) -> bool:
    return method in METHODS and path is not None and _route(path)


def tap_kind(label: str) -> bool:
    m = _TAP.fullmatch(label)
    if not m or m["screen"] not in SCREENS or m["control"] not in CONTROLS:
        return False
    return m["method"] is None or _request(m["method"], m["path"])


def screen_change(label: str) -> bool:
    m = _CHANGE.fullmatch(label)
    if not m or m["from"] not in SCREENS or m["to"] not in SCREENS:
        return False
    cause = m["cause"]
    if cause in ("tap", "none"):
        return True
    kind, _, event = cause.partition(" ")
    return kind == "socket" and event in SOCKET_EVENTS


def screen(label: str) -> bool:
    return label in SCREENS


def change(label: str) -> bool:
    return label in CHANGES


def lost_tap(label: str) -> bool:
    return label in LOST_TAPS


def error(label: str) -> bool:
    where, _, what = label.partition(" ")
    return where in ERROR_WHERE and what in ERROR_WHAT


def request(label: str) -> bool:
    m = _REQUEST.fullmatch(label)
    return bool(m) and _request(m["method"], m["path"])
