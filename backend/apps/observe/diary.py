"""The evening's diary: the plain events a table hears, for a reader who looks for what
the game should do better. Kept 30 days in Redis, then gone.

It costs no trip: ``ride`` is asked by the live channel layer
(``apps/core/channel_layer.py``) for a script to go WITH its first question for the
messages it is sending anyway. One that fails is dropped, silently for players. It is
written also when nobody listens: a nightfall it missed would leave its clock running.

What may be kept is an ALLOWED list, ``_says`` below: an event it does not name, and
every field it does not read, stays out. A line is made of this file's own words, whole
numbers, words of the closed lists and players as LETTERS. So never a name, a table's
code, an id, who had which card, what anyone did at night, who voted or did not, for
whom, or who won. The letters are drawn anew each evening. The list that knows whose they are is not
part of the diary and goes ``PAUSE_SECONDS`` after the table's last event, which is also
where an evening ends. Only the owner reads it (``views.DiaryView``).

A night lasts as long as somebody with a choice takes, so its length would tell who held
such a card. The diary's clock therefore STANDS STILL from the night's first part to the
talk, and of all that happens meanwhile it says only that each part began. The server's
waits for a phone that is away run on, though, and one that ends in the talk would give
the night's length away: so while a phone dealt in is not here as the talk opens, the
clock stands still until it is, or to the next deal. For the same reason a phone that is
gone is counted as "still out", never apart, and a host changed by the server's wait is
not told: the table's next line says who hosts. A nightfall that never arrived (a send
that failed) takes the clock back to the line before the talk.

The vote's length would tell that somebody did not vote: the clock stands still for it
too.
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
from string import ascii_uppercase
from typing import Any

from django.conf import settings

from channels.layers import get_channel_layer

from apps.core.loop_calls import async_to_sync

from .vocabulary import DECK_WORDS, LENGTHS, ROLES

logger = logging.getLogger(__name__)

# Written only when on (``apps.py``).
ON = True
KEEP_SECONDS = 30 * 24 * 3600
PAUSE_SECONDS = 2 * 3600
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
# (a list of name and value: only what changed is written). ``{7}`` is player 7, ``[..]``
# several, told in the order of their letters. ``night`` is a part of it that begins;
# ``day`` ends it, ``deal`` begins a game. ``people``: who would be dealt in, by id;
# ``phone`` and ``here``: one's phone came or went; ``over``: its game has ended.
# ``talk`` and ``vote`` begin those. ``count``: a line of who is done. ``order`` is the
# evening's letters, shuffled.
# What is known of the evening is read once and written once, however many entries.
SCRIPT = """
local now, keep, pause = tonumber(ARGV[1]), tonumber(ARGV[3]), tonumber(ARGV[4])
local base = ARGV[7]
local known, changed, lines, found, had = {}, {}, {}, {}, {}

local function put(at, name, value)
  known[at][name] = value
  changed[at][#changed[at] + 1] = name
  changed[at][#changed[at] + 1] = value
end

local function open(e)
  local at = KEYS[e.at]
  if not e.opens then
    if found[at] == nil then found[at] = redis.call('GET', at) end
    at = found[at]
    if not at then return nil end
  end
  if not known[at] then
    local flat, now_known = redis.call('HGETALL', at), {}
    for i = 1, #flat, 2 do now_known[flat[i]] = flat[i + 1] end
    known[at], changed[at], lines[at] = now_known, {}, {}
    had[at] = now_known.size ~= nil
  end
  if not known[at].id then
    if not e.opens then return nil end
    put(at, 'id', e.new)
    put(at, 'order', e.order)
    put(at, 'began', now)
    redis.call('ZREMRANGEBYSCORE', KEYS[1], '-inf', now - keep)
    local over = redis.call('ZCARD', KEYS[1]) + 1 - tonumber(ARGV[6])
    if over > 0 then
      for _, old in ipairs(redis.call('ZRANGE', KEYS[1], 0, over - 1)) do
        redis.call('ZREM', KEYS[1], old)
        redis.call('DEL', base .. old)
      end
    end
    redis.call('ZADD', KEYS[1], now - now % 3600, e.new)
    redis.call('EXPIRE', KEYS[1], keep)
  end
  return at
end

local function letters(at, text)
  text = string.gsub(text, '{(%d+)}', function(who)
    if not known[at]['p' .. who] then
      local n = tonumber(known[at].people or 0)
      local letter = string.sub(known[at].order, n % 26 + 1, n % 26 + 1)
      if n >= 26 then letter = letter .. math.floor(n / 26) end
      put(at, 'people', n + 1)
      put(at, 'p' .. who, letter)
    end
    return known[at]['p' .. who]
  end)
  return (string.gsub(text, '%[(.-)%]', function(several)
    local each = {}
    for one in string.gmatch(several, '%S+') do each[#each + 1] = one end
    table.sort(each)
    return table.concat(each, ' ')
  end))
end

local function is(at, name)
  return known[at][name] and known[at][name] ~= ''
end

local function all_here(at)
  if not is(at, 'dealt') then return false end
  for who in string.gmatch(known[at].dealt, '%d+') do
    if not is(at, 'here' .. who) then return false end
  end
  return true
end

-- Whether this may be told: by night only that a part of it begins. The clock stops
-- there, and runs again once it is day and every phone dealt in is here, or at the next
-- deal. It also stops from the vote's beginning to its end.
-- A phone's line belongs to one game: at the end it goes back to the table, which looks
-- like a phone that is gone. It counts for the game being played, and no other.
local function told(at, e)
  if e.phone and known[at].game ~= KEYS[e.at] then return false end
  if e.game then put(at, 'game', KEYS[e.game]) end
  if e.over then put(at, 'game', '') end
  if e.people then put(at, 'seated', e.people) end
  if e.phone then put(at, 'here' .. e.phone, e.here and '1' or '') end
  if e.deal then
    put(at, 'dealt', known[at].seated or '')
    put(at, 'night_to_come', '1')
    for who in string.gmatch(known[at].dealt, '%d+') do put(at, 'here' .. who, '') end
  end
  if e.night then
    if is(at, 'dark') and tonumber(known[at].part) == e.night then return false end
    if not is(at, 'stopped') then put(at, 'stopped', now) end
    put(at, 'dark', '1')
    put(at, 'night_to_come', '')
    put(at, 'part', e.night)
    return true
  end
  if e.day and is(at, 'dark') then put(at, 'dark', '') end
  if is(at, 'dark') then return false end
  if e.talk and is(at, 'night_to_come') then
    put(at, 'night_to_come', '')
    if not is(at, 'stopped') then put(at, 'stopped', known[at].heard or now) end
  end
  if e.day then put(at, 'vote', e.vote and '1' or '') end
  if e.vote and not is(at, 'stopped') then put(at, 'stopped', now) end
  if is(at, 'stopped') and (e.deal or (all_here(at) and not is(at, 'vote'))) then
    put(at, 'began', known[at].began + now - known[at].stopped)
    put(at, 'stopped', '')
  end
  return true
end

for _, e in ipairs(cjson.decode(ARGV[2])) do
  local at = open(e)
  if at and told(at, e) then
    local line = e.line and letters(at, e.line)
    if e.table then
      local news = {}
      for _, pair in ipairs(e.table) do
        local value = letters(at, pair[2])
        if known[at]['was ' .. pair[1]] ~= value then
          put(at, 'was ' .. pair[1], value)
          news[#news + 1] = pair[1] .. ' ' .. value
        end
      end
      if #news > 0 then line = 'table: ' .. table.concat(news, ', ') end
    end
    if e.game then
      redis.call('SET', KEYS[e.game], at, 'EX', pause)
      found[KEYS[e.game]] = at
    end
    -- Not the same thing twice. A count is told when it changes, whatever came between:
    -- it is sent again when a phone begins to count as gone.
    local before = e.count and 'count' or 'last'
    if line and line ~= known[at][before] then
      put(at, before, line)
      local clock = now
      if is(at, 'stopped') then clock = known[at].stopped end
      line = math.max(0, clock - known[at].began) .. ' ' .. line
      local size = tonumber(known[at].size or 0) + #line
      if size <= tonumber(ARGV[5]) then
        put(at, 'size', size)
        lines[at][#lines[at] + 1] = line
        put(at, 'heard', now)
      end
    end
  end
end

for at, evening in pairs(known) do
  local gone = false
  if #lines[at] > 0 then
    local list = base .. evening.id
    if redis.call('RPUSH', list, unpack(lines[at])) == #lines[at] then
      -- Its first lines; or it had some, and was one evening too many: then it is over.
      gone = had[at]
      if gone then
        redis.call('DEL', list, at)
      else
        redis.call('EXPIRE', list, keep)
      end
    end
  end
  -- An evening ends a pause after its last event, give or take a tenth of one.
  local held = tonumber(evening.held or 0)
  local hold = not gone and #changed[at] > 0 and now - held > pause / 10
  if hold then put(at, 'held', now) end
  if not gone and #changed[at] > 0 then redis.call('HSET', at, unpack(changed[at])) end
  if hold then redis.call('EXPIRE', at, pause) end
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


def _players(values: list[Any]) -> str:
    return f"[{' '.join(_player(value) for value in values)}]" if values else "nobody"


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
    asked = data["settings"]
    who: list[tuple[str, Callable[[], str]]] = [
        ("seated", lambda: _players([p["user"]["id"] for p in seated])),
        (
            "phones here",
            lambda: _players([p["user"]["id"] for p in seated if p["connected"]]),
        ),
        ("host", lambda: _player(data["host"]["id"])),
        (
            "practice players",
            lambda: _players([p["user"]["id"] for p in seated if p.get("practice")]),
        ),
    ]
    if "deck" in asked:
        who.append(("deck", lambda: _word(asked["deck"], DECK_WORDS)))
    if "deck_chip" in asked:
        who.append(("kind", lambda: _word(asked["deck_chip"], DECK_WORDS)))
    if asked.get("roles"):
        who.append(("cards", lambda: _cards(asked["roles"])))
    lengths = data.get("lengths") or {}
    who += [
        (name, lambda name=name: str(_whole(lengths[name])))
        for name in sorted(LENGTHS & lengths.keys())
    ]
    said = []
    for name, value in who:
        try:
            said.append((name, value()))
        except (KeyError, TypeError, ValueError, AttributeError) as why:
            # This one stays out; the rest of the table is still told.
            logger.info("Not in the diary: %s, %s", name, type(why).__name__)
    return said


def _cards(roles: dict[str, Any]) -> str:
    cards = sorted((_word(role, ROLES), _whole(n)) for role, n in roles.items())
    return " ".join(f"{role}*{n}" for role, n in cards)


# Not the vote's: its counts would tell who did not vote.
_STAGES = frozenset({"look", "talk"})
_PHASES = frozenset({"discussion", "voting"})
# Not the server's own changes ("handover", "returned"): one waits from before the night.
_HOST = frozenset({"transferred", "left"})

# The ALLOWED list: per event of the server's, the one thing kept of it.
_says: dict[str, Callable[[dict[str, Any], float], str | list[tuple[str, str]]]] = {
    "lobby.update": _table,
    "game.started": lambda e, now: "cards dealt",
    "progress": lambda e, now: (
        f"{_word(e['stage'], _STAGES)}: {_whole(e['done'])} done, still out"
        f" {_players([*e.get('pending', ()), *e.get('gone', ())])}"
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


# What there is only by day: a night is over, however it ended.
_DAY = frozenset(
    {"game.started", "phase.change", "vote.reveal", "game.results", "play.again"}
)
_DEAL = frozenset({"game.started", "play.again"})


def _shuffled() -> str:
    return "".join(secrets.SystemRandom().sample(ascii_uppercase, 26))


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
        if event["type"] == "night.window":
            entry["night"] = event["window"]
        elif event["type"] in _DAY:
            entry["day"] = True
            entry["deal"] = event["type"] in _DEAL
            entry["talk"] = event.get("phase") == "discussion"
            entry["vote"] = event.get("phase") == "voting"
        elif event["type"] == "player.presence":
            entry["phone"], entry["here"] = event["player_id"], event["connected"]
        elif event["type"] == "lobby.update":
            seated = event["data"]["players"]
            entry["people"] = " ".join(
                str(p["user"]["id"]) for p in seated if not p.get("practice")
            )
        elif event["type"] == "progress":
            entry["count"] = True
        if event["type"] == "game.results":
            entry["over"] = True
        if event["type"] == "game.started":
            entry["game"] = f"game_{event['game_id']}"
        kept.append(entry)
    return kept


def _base(prefix: str) -> str:
    """What every key of the diary begins with. The braces make them one hash tag: the
    script finds some keys by itself, and a Redis that locks by key lets a script touch
    only the keys it names and those of the same tag."""
    return f"{prefix}:{{diary}}:"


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
    base = _base(prefix)
    keys = [base + "evenings"]
    for entry in kept:
        keys.append(_now_key(base, entry.pop("group")))
        entry["at"] = len(keys)
        if entry["opens"]:
            entry["new"], entry["order"] = secrets.token_hex(8), _shuffled()
        if game := entry.pop("game", None):
            keys.append(_now_key(base, game))
            entry["game"] = len(keys)
    limits = [KEEP_SECONDS, PAUSE_SECONDS, MOST_BYTES, MOST_EVENINGS]
    return SCRIPT, keys, [int(now), json.dumps(kept), *limits, base]


async def _read(layer: Any, last: int) -> list[dict[str, Any]]:
    base = _base(layer.prefix)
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
