"""The tables the phone sits at (`just play-through --table <name>`): each its seats,
its deck, the phone's games as host and its game as a guest. script.py plays them;
.claude/guardrails/tests/test_play_through_tables.py holds that every role that wakes
at night, read from the server's own registry, is the phone's in some game here.
"""

import copy

# The bots, in the order they sit down. The host bot makes the table of the join leg
# and hosts the guest leg; the phone is GUEST there and "Host" in the host leg.
NAMES = ["Bea", "Cal", "Dan", "Eve", "Fay", "Gus", "Hal", "Ivy", "Jon"]
HOST_BOT = "Ada"
GUEST = "Zoe"
WORDS = {
    4: "four",
    5: "five",
    6: "six",
    7: "seven",
    8: "eight",
    9: "nine",
    10: "ten",
}


class Table:
    """A table: `games` are (the phone's role, the bots' roles in their order, the
    centre) with the phone as host; `guest` the same with the phone as a guest (the
    host bot first). `counted`: set for its number of seats, so 02 counts each join
    in words the tool can see ("5 of 6"). `setup` false: the phone never opens 03.
    `quick`: five roles put in and taken out there in ten quick taps (quick_taps.py)."""

    def __init__(
        self,
        about,
        seats,
        deck,
        games,
        guest=None,
        counted=False,
        setup=True,
        quick=(),
    ):
        self.about, self.seats, self.deck, self.setup = about, seats, deck, setup
        self.games, self.guest, self.counted = games, guest, counted
        self.quick = quick
        for mine, theirs, centre in games + ([guest] if guest else []):
            dealt = [mine, *theirs, *centre]
            if len(theirs) != seats - 1 or sorted(dealt) != sorted(self.cards()):
                raise ValueError(f"{about}: a game of {mine} does not fit its deck")

    def __str__(self):
        return self.about

    def twice(self):
        """This table with its games played over again, seat for seat."""
        again = copy.copy(self)
        again.games = self.games * 2
        return again

    def cards(self):
        return [role for role, n in self.deck.items() for _ in range(n)]

    def bots(self, guest=False):
        return (
            [HOST_BOT, *NAMES[: self.seats - 2]] if guest else NAMES[: self.seats - 1]
        )

    def roles(self):
        """The phone's role in each of its games, host and guest."""
        return [g[0] for g in self.games + ([self.guest] if self.guest else [])]


async def bots_open(bots, game, names):
    """Each bot opens the game just dealt, before the next moment begins: the server
    stops waiting for a player who has not, 25 s after the deal
    (backend/apps/onuw/game_presence.py)."""
    for n in names:
        r = await bots.call("GET", f"/onuw/games/{game}/me/", n)
        if r.status_code >= 400:
            raise RuntimeError(
                f"{n} could not open the game: {r.status_code} {r.text[:200]}"
            )


class _NoTable:
    """The bots and the server, doing nothing."""

    async def new_table(self):
        return "CODE"

    async def join(self, _name):
        return None

    async def settings(self, _settings):
        return None

    async def host_settings(self, _settings):
        return None

    async def host_start(self):
        return None

    async def host_play_again(self):
        return None

    def force(self, *_a):
        return None

    async def all_open(self):
        return None

    async def all_ready(self, *_a, **_k):
        return None

    def night(self):
        return None

    async def all_lock(self):
        return None


TABLES = {
    "four": Table(
        "4 seats: the phone and three bots, 6 kinds of role",
        4,
        {
            "Werewolf": 2,
            "Seer": 1,
            "Troublemaker": 1,
            "Drunk": 1,
            "Villager": 1,
            "Insomniac": 1,
        },
        [
            (
                "Drunk",
                ["Werewolf", "Seer", "Villager"],
                ["Werewolf", "Troublemaker", "Insomniac"],
            ),
            (
                "Troublemaker",
                ["Seer", "Werewolf", "Drunk"],
                ["Werewolf", "Villager", "Insomniac"],
            ),
            (
                "Villager",
                ["Werewolf", "Werewolf", "Seer"],
                ["Troublemaker", "Drunk", "Insomniac"],
            ),
            (
                "Werewolf",
                ["Werewolf", "Seer", "Troublemaker"],
                ["Drunk", "Villager", "Insomniac"],
            ),
            (
                "Insomniac",
                ["Werewolf", "Werewolf", "Seer"],
                ["Troublemaker", "Drunk", "Villager"],
            ),
        ],
        # The Seer with 4 players: her "or" between the players and the centre.
        guest=(
            "Seer",
            ["Werewolf", "Troublemaker", "Villager"],
            ["Werewolf", "Drunk", "Insomniac"],
        ),
    ),
    # The owner's table of 28 November 2026 (the role images had gone): six
    # seats, nine cards of eight kinds, five of the six people guests.
    "owners": Table(
        "6 seats: the phone and five bots, 8 kinds of role (the owner's table)",
        6,
        {
            "Werewolf": 2,
            "Seer": 1,
            "Robber": 1,
            "Troublemaker": 1,
            "Drunk": 1,
            "Insomniac": 1,
            "Minion": 1,
            "Villager": 1,
        },
        [
            (
                "Minion",
                ["Werewolf", "Seer", "Werewolf", "Villager", "Insomniac"],
                ["Robber", "Troublemaker", "Drunk"],
            ),
            (
                "Robber",
                ["Werewolf", "Seer", "Troublemaker", "Minion", "Villager"],
                ["Werewolf", "Drunk", "Insomniac"],
            ),
            (
                "Seer",
                ["Werewolf", "Werewolf", "Robber", "Drunk", "Insomniac"],
                ["Troublemaker", "Minion", "Villager"],
            ),
        ],
        guest=(
            "Troublemaker",
            ["Werewolf", "Seer", "Minion", "Villager", "Insomniac"],
            ["Werewolf", "Robber", "Drunk"],
        ),
        counted=True,
    ),
    # The roles the other tables leave out: the Doppelganger's own window (the
    # village asleep, 05, for everyone else) and the Masons.
    "wakers": Table(
        "5 seats: the phone and four bots, the Doppelganger and the Masons",
        5,
        {
            "Doppelganger": 1,
            "Mason": 2,
            "Werewolf": 2,
            "Seer": 1,
            "Robber": 1,
            "Villager": 1,
        },
        [
            (
                "Mason",
                ["Mason", "Werewolf", "Seer", "Werewolf"],
                ["Doppelganger", "Robber", "Villager"],
            ),
            (
                "Doppelganger",
                ["Villager", "Werewolf", "Mason", "Mason"],
                ["Werewolf", "Seer", "Robber"],
            ),
        ],
        counted=True,
    ),
    # The two tables `just hill` measures (hill.py): one game each, the same every time.
    "five": Table(
        "5 seats: the phone and four bots, as `just hill` measures",
        5,
        {
            "Werewolf": 2,
            "Seer": 1,
            "Robber": 1,
            "Troublemaker": 1,
            "Drunk": 1,
            "Insomniac": 1,
            "Villager": 1,
        },
        [
            (
                "Troublemaker",
                ["Werewolf", "Seer", "Robber", "Villager"],
                ["Werewolf", "Drunk", "Insomniac"],
            ),
        ],
        counted=True,
        setup=False,
    ),
    # `just hill --tables eight`: ten quick taps on roles before its game. A table of its
    # own, so that the games at five and ten stay as they are. Eleven cards leave out five
    # roles only with the Doppelganger in: she lies in the middle, so nobody waits for her.
    "eight": Table(
        "8 seats: the phone and seven bots, ten quick taps at the set-up",
        8,
        {
            "Werewolf": 2,
            "Mason": 2,
            "Seer": 1,
            "Troublemaker": 1,
            "Tanner": 1,
            "Doppelganger": 1,
            "Villager": 3,
        },
        [
            (
                "Troublemaker",
                [
                    "Werewolf",
                    "Seer",
                    "Mason",
                    "Werewolf",
                    "Mason",
                    "Tanner",
                    "Villager",
                ],
                ["Doppelganger", "Villager", "Villager"],
            ),
        ],
        counted=True,
        setup=False,
        quick=("Minion", "Robber", "Drunk", "Insomniac", "Hunter"),
    ),
    "ten": Table(
        "10 seats, the most: the phone and nine bots, as `just hill` measures",
        10,
        {
            "Werewolf": 2,
            "Seer": 1,
            "Robber": 1,
            "Troublemaker": 1,
            "Drunk": 1,
            "Insomniac": 1,
            "Minion": 1,
            "Mason": 2,
            "Villager": 3,
        },
        [
            (
                "Troublemaker",
                [
                    "Werewolf",
                    "Seer",
                    "Robber",
                    "Werewolf",
                    "Drunk",
                    "Insomniac",
                    "Minion",
                    "Mason",
                    "Mason",
                ],
                ["Villager", "Villager", "Villager"],
            ),
        ],
        counted=True,
        setup=False,
    ),
}
