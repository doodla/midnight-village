"""Who may use the host's buttons: written from the docstring of ``apps/core/host.py`` and
``docs/specs/onuw/api-contract-v2.md`` alone, before reading the code. Time is a number of seconds."""

import os

# 1: also stop at the finding "a host who deals with only the last game's socket open"
STRICT = os.environ.get("HOST_STRICT") == "1"
STALE = 40.0  # presence.py: a user is connected while one of their rows was seen within 40 s
SLACK = (
    2.5  # the check looks again no sooner than a second after, and real time passes too
)


class Sock:
    def __init__(self, uid, scope, at):
        self.uid, self.scope, self.seen, self.end, self.closed = (
            uid,
            scope,
            at,
            None,
            False,
        )


class RuleError(AssertionError):
    pass


class HostModel:
    def __init__(self, owner, period, at):
        self.members, self.practice = [owner], set()  # join order
        self.owner, self.acting, self.period = owner, None, period
        self.game = None  # the newest game
        self.socks = []
        self.came = {owner: at}  # no socket ever: away since they sat down
        self.told = []  # (host, original, reason) the table must hear now, in order
        self.ways = {}  # how often two readings of "next in join order" differ, and which was right
        self.wait = {}  # when the present situation (host away, somebody here) began
        self.dealt_at = None

    # -- presence -----------------------------------------------------------
    def host(self):
        return self.acting or self.owner

    def counts(self, s):
        return s.scope == "lobby" or s.scope == self.game

    def here(self, uid, now):
        """True, False, or None on the edge of the 40 s."""
        best = False
        for s in self.socks:
            if s.uid != uid or not self.counts(s) or s.closed:
                continue
            if s.end is None:
                return True
            left = s.seen + STALE - now
            if left > SLACK:
                return True
            if left > -SLACK:
                best = None
        return best

    def away(self, uid, old_games=True):
        """(earliest, latest) moment the person's last socket that counts was gone."""
        lo = hi = self.came.get(uid, 0.0)
        for s in self.socks:
            if s.uid != uid:
                continue
            if s.scope != "lobby" and s.scope != self.game:
                # a socket on the game before: it stopped counting at the deal
                last = getattr(s, "until", None)
                if last is not None and old_games:
                    lo, hi = max(lo, last[0]), max(hi, last[1])
                continue
            if s.closed:
                lo, hi = max(lo, s.end), max(hi, s.end)
            elif s.end is not None:
                lo, hi = max(lo, s.seen), max(hi, s.seen + STALE)
        return lo, hi

    def next_up(self, now, after=None):
        """Members who may be next: (sure answers by each reading, all who are possible)."""
        order = [
            m
            for m in self.members
            if m not in self.practice and m not in (self.owner, after)
        ]
        sure = [m for m in order if self.here(m, now) is True]
        maybe = [m for m in order if self.here(m, now) is not False]
        first = sure[0] if sure else None
        possible = (
            maybe[: maybe.index(first) + 1] if first is not None else [*maybe, None]
        )
        return first, possible

    # -- what happens -------------------------------------------------------
    def open(self, uid, scope, now):
        s = Sock(uid, scope, now)
        self.socks.append(s)
        if uid == self.owner and self.counts(s) and self.acting is not None:
            self.acting = None
            self.told.append((self.owner, self.owner, "returned"))
        return s

    def close(self, s, now):
        s.end, s.closed = now, True

    def die(self, s, now):
        s.end = now

    def join(self, uid, now, practice=False):
        self.members.append(uid)
        self.came[uid] = now
        if practice:
            self.practice.add(uid)

    def deal(self, game, now):
        for s in self.socks:
            if s.scope == self.game and self.game is not None:
                s.until = (
                    (s.end, s.end) if s.closed
                    else (s.seen, min(now, s.seen + STALE)) if s.end is not None
                    else (now, now)
                )  # fmt: skip
        self.game, self.dealt_at = game, now

    def leave(self, uid, now, server):
        """``server``: (owner, acting) after it, used only on the edge of the 40 s."""
        self.members.remove(uid)
        self.practice.discard(uid)
        people = [m for m in self.members if m not in self.practice]
        if not people:
            return "deleted"
        if uid == self.owner:
            sure = [m for m in people if self.here(m, now) is True]
            maybe = [m for m in people if self.here(m, now) is None]
            want = sure[0] if sure else people[0]
            if server[0] != want and server[0] in maybe:
                want = server[0]
            self.owner, self.acting = want, None
            self.told.append((want, want, "transferred"))
        elif uid == self.acting:
            first, possible = self.next_up(now)
            self.acting = server[1] if server[1] in possible else first
            self.told.append(
                (self.host(), self.owner, "handover" if self.acting else "returned")
            )
        return None

    # -- the waiting --------------------------------------------------------
    def handed(self, to, now, what):
        """The server passed the role to ``to`` by itself at ``now``: was that right?"""
        host = self.host()
        if self.period == 0:
            raise RuleError(f"{what}: handover is off and the role went {host} -> {to}")
        if self.here(host, now) is True:
            raise RuleError(f"{what}: the role went {host} -> {to} with the host here")
        lo, _ = self.away(host)
        early = now < lo + self.period - 0.6
        if (
            early
            and not STRICT
            and now >= self.away(host, old_games=False)[0] + self.period - 0.6
        ):
            self.ways["KNOWN: host dealt from the old game's socket"] = (
                1 + self.ways.get("KNOWN: host dealt from the old game's socket", 0)
            )
            early = False
        if early:
            raise RuleError(
                f"{what}: the role went {host} -> {to} after {now - lo:.1f} s of {self.period}"
            )
        first, possible = self.next_up(now, after=host)
        order = [m for m in self.members if m != self.owner]
        if (
            self.acting in order
        ):  # the other reading: the next AFTER the one who is away, around the table
            k = order.index(self.acting)
            turn = [
                m
                for m in order[k + 1 :] + order[:k]
                if self.here(m, now) and m not in self.practice
            ]
            if turn and first is not None and turn[0] != first:
                which = (
                    "first" if to == first else "after" if to == turn[0] else "neither"
                )
                self.ways[which] = self.ways.get(which, 0) + 1
        if to not in possible or to is None:
            raise RuleError(
                f"{what}: the role went {host} -> {to}, the next one here is {first} of {self.members}"
            )
        self.acting = to
        self.wait = {}

    def overdue(self, now):
        """Text if the role should have passed on by now, else None."""
        host = self.host()
        first, _ = self.next_up(now, after=host)
        if self.period == 0 or self.here(host, now) is not False or first is None:
            self.wait = {}
            return None
        key = (host, self.period)
        since = self.wait.get(key)
        if since is None:
            self.wait = {key: now}
            since = now
        _, hi = self.away(host)
        due = max(hi + self.period, since) + SLACK
        if now > due:
            known = None
            if self.away(host, old_games=False)[1] < hi:
                known = "KNOWN: host dealt from the old game's socket, no clock"
            elif not any(s.uid == host for s in self.socks):
                known = "KNOWN: a host who never opened a socket keeps the role"
            if known and not STRICT:
                self.ways[known] = 1 + self.ways.get(known, 0)
                self.wait = {key: now + 1e6}
                return None
            return f"host {host} away since {hi:.1f} at the latest, period {self.period}, {first} is here since {since:.1f}, now {now:.1f}"
        return None
