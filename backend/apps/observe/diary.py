"""The evening's diary: the plain events a table hears, for a reader who looks for what
the game should do better. Kept 30 days in Redis, then gone.

It costs no trip: ``ride`` is asked by the live channel layer
(``apps/core/channel_layer.py``) for a second script to go WITH the messages it is
sending anyway. One that fails is dropped, silently for players. Nobody connected:
nothing is sent, so nothing is written.

What may be kept is an ALLOWED list, ``_says`` below: an event it does not name, and
every field it does not read, stays out. A line is made of this file's own words, whole
numbers, words of the closed lists and players as LETTERS. So never a name, a table's
code, an id, who had which card, what anyone did at night, whom anyone voted for, or who
won. The letters are given anew each evening. The list that knows whose they are is not
part of the diary and goes ``PAUSE_SECONDS`` after the table's last event, which is also
where an evening ends. Only the owner reads it (``views.DiaryView``).
"""

from __future__ import annotations

import hashlib
import hmac
import json
import logging
import re
import secrets
import time
from collections.abc import Callable
from datetime import UTC, datetime
from typing import Any

from django.conf import settings

from asgiref.sync import async_to_sync
from channels.layers import get_channel_layer

from .vocabulary import DECK_WORDS, LENGTHS, ROLES

logger = logging.getLogger(__name__)

KEEP_SECONDS = 30 * 24 * 3600
PAUSE_SECONDS = 6 * 3600
# The hard cap on what it may take from the live tables' Redis: 300 evenings of 64 KB,
# 20 MB of the free plan's 256. An evening of 5 games is about 10 KB.
MOST_BYTES = 64_000
MOST_EVENINGS = 300  # the oldest goes first

# The groups the whole table hears. A player's own group ends in ``_player_<id>``.
_TABLE = re.compile(r"lobby_[A-Za-z0-9]+")
_GAME = re.compile(r"game_[0-9a-f-]{36}")

# KEYS: 1 the list of evenings; 2.. for each entry its table's or game's "now".
# ARGV: now, the entries (JSON), seconds to keep, to pause, most bytes, most evenings,
# what every key here begins with.
# An entry: ``at`` (its place in KEYS), ``opens`` (a table's: may begin an evening),
# ``game`` (a "now" to be the same evening), ``new`` (a random id), ``line``, or ``table``
# (a list of name and value: only what changed is written). ``{7}`` is player 7.
SCRIPT = """
local now, keep, pause = tonumber(ARGV[1]), tonumber(ARGV[3]), tonumber(ARGV[4])
local base = ARGV[7]
for _, e in ipairs(cjson.decode(ARGV[2])) do
  local at = KEYS[e.at]
  if not e.opens then at = redis.call('GET', at) end
  if at then
    local id = redis.call('HGET', at, 'id')
    if not id and e.opens then
      id = e.new
      redis.call('HSET', at, 'id', id, 'began', now, 'n', 0)
      redis.call('ZREMRANGEBYSCORE', KEYS[1], '-inf', now - keep)
      redis.call('ZADD', KEYS[1], now - now % 3600, id)
      redis.call('EXPIRE', KEYS[1], keep)
      while redis.call('ZCARD', KEYS[1]) > tonumber(ARGV[6]) do
        local old = redis.call('ZRANGE', KEYS[1], 0, 0)[1]
        redis.call('ZREM', KEYS[1], old)
        redis.call('DEL', base .. old)
      end
    end
    if id then
      local function letters(text)
        return (string.gsub(text, '{(%d+)}', function(who)
          local letter = redis.call('HGET', at, 'p' .. who)
          if not letter then
            local n = redis.call('HINCRBY', at, 'n', 1) - 1
            letter = string.char(65 + n % 26)
            if n >= 26 then letter = letter .. math.floor(n / 26) end
            redis.call('HSET', at, 'p' .. who, letter)
          end
          return letter
        end))
      end
      local line = e.line and letters(e.line)
      if e.table then
        local changed = {}
        for _, pair in ipairs(e.table) do
          local value = letters(pair[2])
          if redis.call('HGET', at, 'was ' .. pair[1]) ~= value then
            redis.call('HSET', at, 'was ' .. pair[1], value)
            changed[#changed + 1] = pair[1] .. ' ' .. value
          end
        end
        if #changed > 0 then line = 'table: ' .. table.concat(changed, ', ') end
      end
      if e.game then redis.call('SET', KEYS[e.game], at, 'EX', pause) end
      if line then
        line = now - tonumber(redis.call('HGET', at, 'began')) .. ' ' .. line
        local size = redis.call('HINCRBY', at, 'size', #line)
        if size > tonumber(ARGV[5]) then line = nil end
      end
      if line then
        local lines = redis.call('RPUSH', base .. id, line)
        if lines == 1 then redis.call('EXPIRE', base .. id, keep) end
      end
      redis.call('EXPIRE', at, pause)
      if not e.opens then redis.call('EXPIRE', KEYS[e.at], pause) end
    end
  end
end
return 1
"""

Entry = dict[str, Any]


def _whole(value: Any) -> int:
    if isinstance(value, bool) or not isinstance(value, int):
        raise TypeError("not a whole number")
    return value


def _player(value: Any) -> str:
    return f"{{{_whole(value)}}}"


def _players(values: Any) -> str:
    return " ".join(_player(value) for value in values) or "nobody"


def _word(value: Any, allowed: frozenset[str]) -> str:
    if value not in allowed:
        raise ValueError("not an allowed word")
    return value


def _left(event: dict[str, Any], now: float) -> str:
    deadline = event.get("deadline")
    if not deadline:
        return "no time limit"
    return f"{round(datetime.fromisoformat(deadline).timestamp() - now)} s to go"


def _table(event: dict[str, Any], now: float) -> list[tuple[str, str]]:
    data = event["data"]
    seated = data["players"]
    practice = [p["user"]["id"] for p in seated if p.get("practice")]
    asked = data["settings"]
    said = [
        ("seated", _players(p["user"]["id"] for p in seated)),
        ("phones here", _players(p["user"]["id"] for p in seated if p["connected"])),
        ("host", _player(data["host"]["id"])),
        ("practice players", _players(practice)),
    ]
    if "deck" in asked:
        said.append(("deck", _word(asked["deck"], DECK_WORDS)))
    if "deck_chip" in asked:
        said.append(("kind", _word(asked["deck_chip"], DECK_WORDS)))
    if roles := asked.get("roles"):
        cards = sorted((_word(role, ROLES), _whole(n)) for role, n in roles.items())
        said.append(("cards", " ".join(f"{role}*{n}" for role, n in cards)))
    said += [
        (_word(name, LENGTHS), str(_whole(seconds)))
        for name, seconds in sorted((data.get("lengths") or {}).items())
    ]
    return said


_STAGES = frozenset({"look", "talk", "vote"})
_PHASES = frozenset({"discussion", "voting"})
_HOST = frozenset({"handover", "returned", "transferred", "left"})

# The ALLOWED list: per event of the server's, the one thing kept of it.
_says: dict[str, Callable[[dict[str, Any], float], str | list[tuple[str, str]]]] = {
    "lobby.update": _table,
    "game.started": lambda e, now: "cards dealt",
    "progress": lambda e, now: (
        f"{_word(e['stage'], _STAGES)}: {_whole(e['done'])} of {_whole(e['needed'])}"
        f" done, still out {_players(e.get('pending', ()))},"
        f" gone {_players(e.get('gone', ()))}"
    ),
    "player.presence": lambda e, now: (
        f"phone {_player(e['player_id'])} {'here' if e['connected'] else 'gone'}"
    ),
    "night.window": lambda e, now: f"night part {_whole(e['window'])}, {_left(e, now)}",
    "phase.change": lambda e, now: f"{_word(e['phase'], _PHASES)}, {_left(e, now)}",
    # That they came, and nothing of what they say.
    "vote.reveal": lambda e, now: "votes shown",
    "game.results": lambda e, now: "game over",
    "again.mark": lambda e, now: (
        f"{_player(e['player_id'])} {'wants' if e['again'] else 'no longer wants'}"
        " another game"
    ),
    "play.again": lambda e, now: "play again",
    "host.changed": lambda e, now: (
        f"host now {_player(e['host_id'])}, {_word(e['reason'], _HOST)}"
    ),
}


def entries(messages: list[tuple[str, dict[str, Any]]], now: float) -> list[Entry]:
    """What the diary keeps of these messages, each with the group it was said to."""
    kept: list[Entry] = []
    for group, event in messages:
        says = _says.get(event.get("type", ""))
        opens = _TABLE.fullmatch(group) is not None
        if says is None or not (opens or _GAME.fullmatch(group)):
            continue
        try:
            said = says(event, now)
        except (KeyError, TypeError, ValueError, AttributeError) as why:
            # Not the shape or not the words allowed: this one stays out.
            logger.info("Not in the diary: %s, %s", event["type"], type(why).__name__)
            continue
        entry: Entry = {"group": group, "opens": opens}
        entry["line" if isinstance(said, str) else "table"] = said
        if event["type"] == "game.started":
            entry["game"] = f"game_{event['game_id']}"
        kept.append(entry)
    return kept


def _now_key(base: str, group: str) -> str:
    """A table's or game's place while its evening lasts: not its code or its id."""
    key = settings.SECRET_KEY.encode()
    return base + "now:" + hmac.new(key, group.encode(), hashlib.sha256).hexdigest()


def ride(
    messages: list[tuple[str, dict[str, Any]]], prefix: str
) -> tuple[str, list[str], list[Any]] | None:
    """The script that writes what is kept of ``messages``, its keys and arguments."""
    now = time.time()
    kept = entries(messages, now)
    if not kept:
        return None
    base = f"{prefix}:diary:"
    keys = [base + "evenings"]
    for entry in kept:
        keys.append(_now_key(base, entry.pop("group")))
        entry["at"] = len(keys)
        if entry["opens"]:
            entry["new"] = secrets.token_hex(8)
        if game := entry.pop("game", None):
            keys.append(_now_key(base, game))
            entry["game"] = len(keys)
    limits = [KEEP_SECONDS, PAUSE_SECONDS, MOST_BYTES, MOST_EVENINGS]
    return SCRIPT, keys, [int(now), json.dumps(kept), *limits, base]


async def _read(layer: Any, last: int) -> list[dict[str, Any]]:
    base = f"{layer.prefix}:diary:"
    redis = layer.connection(0)
    found = await redis.zrevrange(base + "evenings", 0, last - 1, withscores=True)
    pipe = redis.pipeline(transaction=False)
    for evening, _ in found:
        pipe.lrange(base + evening.decode(), 0, -1)
    lines = await pipe.execute() if found else []
    return [
        {
            "began": datetime.fromtimestamp(hour, UTC).strftime("%Y-%m-%dT%H:00Z"),
            "lines": [line.decode() for line in kept],
        }
        for (_, hour), kept in zip(found, lines, strict=True)
        if kept
    ]


def evenings(last: int) -> list[dict[str, Any]]:
    """The newest ``last`` evenings kept, newest first: the hour each began in and its
    lines (``<seconds since it began> <what happened>``)."""
    layer = get_channel_layer()
    if not hasattr(layer, "connection"):  # a layer without Redis keeps no diary
        return []
    return async_to_sync(_read)(layer, last)
