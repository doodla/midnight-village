"""Whole games through the real API, judged by a second reading of the rules (``referee_model.py``).

Thousands of other games: ``REFEREE_GAMES=2000 just test-backend tests/onuw/test_referee_games.py -n 2``
(``REFEREE_SEED=<n>`` starts at that seed, and alone plays just that game).
"""

import os
import random

from django.urls import reverse

import pytest

from apps.onuw.models import Phase
from tests.onuw import referee_model as rules
from tests.onuw.picking import pick
from tests.onuw.stages import current_stage
from tests.onuw.test_doppelganger_always_copies import ids_from

pytestmark = pytest.mark.integration

# Between them: every copied role, every way to win, a Minion with no Werewolf, ties, a shot, nobody dead, votes given
# or only picked, choices the server made, cards confirmed, only tapped, or taken back.
KEPT = (2, 3, 22, 32, 164, 196, 224, 259, 265, 352, 355, 428, 570, 599)
FIRST = int(os.environ.get("REFEREE_SEED", "1"))
GAMES = int(os.environ.get("REFEREE_GAMES", "1"))
CHOSEN = {"REFEREE_SEED", "REFEREE_GAMES"} & set(os.environ)
SEEDS = range(FIRST, FIRST + GAMES) if CHOSEN else KEPT
ONCE = "werewolf minion seer robber troublemaker drunk insomniac hunter tanner doppelganger"
POOL = [*ONCE.split(), "werewolf", *["mason"] * 2, *["villager"] * 3]


def deal(rng):
    size = rng.choice([3, 3, 4, 4, 5, 5, 6, 7, 8, 9, 10])
    deck = ["mason"]
    while deck.count("mason") == 1:
        deck = rng.sample(POOL, size + 3)
    return deck[:size], deck[size:]


def random_picks(rng, role, me, size):
    others = [("p", i) for i in range(size) if i != me]
    slots = [("c", i) for i in range(3)]
    if rng.random() < 0.2:  # anything a phone can send, the own card too
        return rng.sample([*others, *slots, ("p", me)], rng.randint(0, 2))
    if role == rules.S and rng.random() < 0.5:
        return rng.sample(slots, 2)
    if role == rules.T:
        return rng.sample(others, 2)
    return [rng.choice(slots if role in (rules.D, rules.W) else others)]


KNOWN = {
    "skip": set(),
    "peek_player": {"target_name", "role", "copied_role"},
    "peek_center": {"center_indices", "roles"},
    "swap_with_player": {"target_name", "new_role"},
    "swap_others": {"player1_name", "player2_name"},
    "swap_with_center": {"card_index"},
    "insomniac": {"current_role"},
    "see_team": {"role_acting_as", "teammate_names", "center_card"},
}


def facts(results, seat_of):
    """What ``night_results`` told a player, in the model's words; anything more than the rules
    let a result say is a fact of its own, which no rule expects."""
    told = []
    for result in results:
        kind, info = result["action_type"], result["revealed_info"]
        more = set(info) - KNOWN.get(kind, set()) - {"nothing_chosen"}
        more |= set(result) - {"action_type", "revealed_info", "wave"}
        if more or kind not in KNOWN:
            told.append(("told too much", kind, sorted(more)))
        if kind == "skip":
            told.append(("nothing",))
        elif kind == "peek_player":
            word = "copied" if "copied_role" in info else "saw_player"
            told.append((word, seat_of[info["target_name"]], info["role"].lower()))
        elif kind == "peek_center":
            seen = [role.lower() for role in info["roles"]]
            told.append(
                ("saw_center", tuple(zip(info["center_indices"], seen, strict=True)))
            )
        elif kind == "swap_with_player":
            told.append(
                ("robbed", seat_of[info["target_name"]], info["new_role"].lower())
            )
        elif kind == "swap_others":
            pair = (info["player1_name"], info["player2_name"])
            told.append(("swapped", frozenset(seat_of[name] for name in pair)))
        elif kind == "swap_with_center":
            told.append(("drank", info["card_index"]))
        elif kind == "insomniac":
            told.append(("own_card", info["current_role"].lower()))
        elif kind == "see_team":
            mason = info["role_acting_as"] == "Mason"
            mates = frozenset(seat_of[name] for name in info["teammate_names"])
            told.append(("team", rules.MA if mason else rules.W, mates))
            if card := info.get("center_card"):
                told.append(("saw_center", ((card["index"], card["role"].lower()),)))
    return told


class Table:
    """One seeded game: played through the API, every phone read after every step."""

    def __init__(self, make_night, seed):
        self.rng = random.Random(seed)  # noqa: S311
        self.dealt, self.center = deal(self.rng)
        self.size, self.story = len(self.dealt), []
        self.names = [f"p{i}" for i in range(self.size)]
        cards = [card.capitalize() for card in self.dealt]
        ids_from(900_000)  # the server draws an idle Drunk's card by player id
        self.night = make_night(
            dict(zip(self.names, cards, strict=True)),
            [card.capitalize() for card in self.center],
            seed=seed,
            night_wave_seconds=30,
            night_doppelganger_window_seconds=10,
            discussion_seconds=60,
            voting_seconds=60,
        )
        self.seed = seed
        self.ids = [self.night.users[name].id for name in self.names]
        self.seat_of_id = {id_: i for i, id_ in enumerate(self.ids)}
        self.seat_of = {self.night.display_name(n): i for i, n in enumerate(self.names)}
        self.told = {i: [] for i in range(self.size)}
        self.asked, self.night_is_over = [], False
        self.taps, self.tapped = random.Random(f"taps {seed}"), {}  # noqa: S311

    def same(self, what, server, by_the_rules):
        assert server == by_the_rules, (
            f"\nSeed {self.seed}: {what}.\n  The server says: {server}\n  The rules say:   {by_the_rules}\n"
            f"{self.tale()}"
        )

    def tale(self):
        return (
            f"  Dealt: {dict(enumerate(self.dealt))}, center {self.center}\n  Then: {'; '.join(self.story)}\n"
            f"  Again: REFEREE_SEED={self.seed} just test-backend tests/onuw/test_referee_games.py"
        )

    def window(self):
        """The night window that is open, or None."""
        game = self.night.refresh()
        return game.current_wave if game.phase == Phase.NIGHT else None

    def read_phones(self):
        for i, name in enumerate(self.names):
            me = self.night.me(name)
            told = facts(me["night_results"], self.seat_of)
            before = self.told[i]
            still = told if self.night_is_over else told[: len(before)]
            self.same(f"what seat {i} was told before, now", still, before)
            self.told[i] = told
            if prompt := me["action_prompt"]:
                own = self.tapped.get(i, [])
                self.same(f"the tapped cards seat {i} sees", prompt["picks"], own)
            if me["phase"] != Phase.RESULTS:
                card = {"original_role": self.dealt[i].capitalize()}
                self.same(f"the card seat {i} is shown", me["your_role"], card)

    def who_is_asked(self, window):
        """{seat: role} for every phone the server asks for a choice in this window now."""
        asked = {}
        for i, name in enumerate(self.names if self.window() == window else ()):
            prompt = self.night.me(name)["action_prompt"]
            if prompt and prompt["chooses_left"] and prompt["kind"] != "none":
                asked[i] = prompt["role_acting_as"].lower()
        self.asked += [asked] if asked else []
        return asked

    def turn(self, seat, role):
        """A player taps, taps again, confirms or does not: (the cards that count, were they confirmed)."""
        acts = self.rng.random() < 0.88
        picks = random_picks(self.rng, role, seat, self.size) if acts else []
        confirms = acts and self.taps.random() < 0.65
        board = [
            random_picks(self.taps, role, seat, self.size)[: self.taps.randint(0, 2)]
            for _ in range(self.taps.choice([0, 0, 1, 2]))
        ]
        board += [picks] if acts and not confirms else []
        for cards in board:
            self.story.append(f"seat {seat} taps {cards} as {role}")
            self.tapped[seat] = self.wire(cards)
            when = 1000 + len(self.story)
            answer = pick(self.night, self.names[seat], self.tapped[seat], when)
            self.same(f"seat {seat}'s tap is taken", answer.status_code, 200)
            self.read_phones()
        if not confirms:
            return (board[-1] if board else []), False
        self.story.append(f"seat {seat} confirms {picks} as {role}")
        self.tapped.pop(seat, None)
        answer = self.night.choose(self.names[seat], self.wire(picks))
        self.same(f"seat {seat}'s choice is taken", answer.status_code, 200)
        self.read_phones()
        return picks, True

    def wire(self, picks):
        return [
            {"player_id": self.ids[i]} if where == "p" else {"center_index": i}
            for where, i in picks
        ]

    def close(self, window):
        self.tapped = {}
        if self.window() == window:
            if self.rng.random() < 0.5:
                self.night.host_close_window()
            else:
                self.night.fire_timer(window)

    def post(self, user, route, body):
        client, game = self.night.client, self.night.game
        client.force_authenticate(user=user)
        body = {"stage": current_stage(game.id), **body}
        with self.night.committed():
            return client.post(
                reverse(f"onuw:{route}", kwargs={"game_id": str(game.id)}),
                body,
                format="json",
            )

    def play_the_night(self):
        looks, picks, confirmed, still_to_confirm = [], {}, True, 0
        self.night.start()
        self.read_phones()
        while confirmed and (asked := self.who_is_asked(1)):
            ((seat, role),) = asked.items()
            cards, confirmed = self.turn(seat, role)
            looks.append(cards)
        if rules.DO in self.dealt + self.center:
            self.same("her window lasts until its clock ends", self.window(), 1)
        self.close(1)
        asked = self.who_is_asked(2)
        look_confirmed = confirmed or len(looks) > 1
        for seat, role in self.rng.sample(sorted(asked.items()), len(asked)):
            picks[seat], confirmed = self.turn(seat, role)
            still_to_confirm += not confirmed
        still_open = self.window() == 2
        self.same("the night waits for a confirm", still_open, still_to_confirm > 0)
        self.close(2)
        self.read_phones()
        return looks, picks, look_confirmed

    def judge_the_night(self, looks, picks, look_confirmed):
        made = {}  # what the server chose for those who did not, from its own log
        for entry in self.night.refresh().night_actions_log:
            if entry.get("made_by_server"):
                target, seat = entry["targets"], self.seat_of_id[entry["player_id"]]
                if entry["role_acting_as"] == "Doppelganger":
                    made["look", seat] = self.seat_of_id[target["player_id"]]
                else:
                    made["drunk", seat] = target["center_index"]
        self.story.append(f"the server chose {made}")
        needed = set()

        def server(kind, seat):
            needed.add((kind, seat))
            return made.get((kind, seat), 0)

        truth = rules.play_night(
            self.dealt,
            self.center,
            looks,
            picks,
            server,
            look_confirmed=look_confirmed,
        )
        self.same(
            "who was asked to choose, one round after another", self.asked, truth.asked
        )
        self.same("who the server had to choose for", set(made), needed)
        for i, told in self.told.items():
            self.same(f"what seat {i} was told", told, truth.learned[i])
        roles = [self.night.role_of(name).current_role.lower() for name in self.names]
        self.same("the cards after the night", roles, truth.cards)
        center = [card.lower() for card in self.night.game.center_cards]
        self.same("the center after the night", center, truth.center)
        self.night_is_over = True  # from here on nobody is told anything new
        return truth

    def play_the_vote(self):
        """Some only pick, some give their vote; when all have given it the vote ends by itself."""
        rng, votes, shown, given, host = self.rng, {}, {}, set(), self.night.host
        self.post(host, "end-discussion", {})
        lean = [rng.randrange(self.size) for _ in range(rng.randint(1, 3))]
        giving = rng.choice([0, 0.5, 1])
        for i in rng.sample(range(self.size), self.size):
            for _ in range(rng.choice([1, 1, 1, 2, 3]) if rng.random() < 0.95 else 0):
                if len(given) == self.size:
                    break
                at = rng.choice([*lean, *lean, rng.randrange(self.size)])
                at = rules.NO_ONE if at == i or rng.random() < 0.12 else at
                target = None if at == rules.NO_ONE else self.ids[at]
                body = {
                    "target_player_id": target,
                    "lock": i in given or rng.random() < giving,
                }
                answer = self.post(self.night.users[self.names[i]], "vote", body)
                self.same(f"seat {i}'s vote is taken", answer.status_code, 200)
                votes[i] = at
                shown[i] = {"target_player_id": target, "locked": body["lock"]}
                given |= {i} if body["lock"] else set()
            if len(given) < self.size:
                self.each_sees_its_own_vote(shown)
        self.story.append(f"votes {votes}, given by {given}")
        ended = self.night.refresh().phase == Phase.RESULTS
        self.same("the vote ended by itself", ended, len(given) == self.size)
        if not ended:
            self.post(host, "reveal-votes", {})
        return votes

    def each_sees_its_own_vote(self, shown):
        for i, name in enumerate(self.names):
            vote = self.night.me(name)["my_vote"]
            self.same(f"the vote seat {i} is shown", vote, shown.get(i))

    def judge_the_end(self, truth, votes):
        end = rules.resolve(truth.cards, truth.copied, votes)
        self.night.client.force_authenticate(user=self.night.host)
        body = self.night.client.get(
            reverse("onuw:results", kwargs={"game_id": str(self.night.game.id)})
        ).data
        seats = {self.seat_of_id[p["player_id"]]: p for p in body["players"]}

        def those(key, value):
            return {i for i, p in seats.items() if p[key] == value}

        self.same("who was hanged", those("elimination_reason", "vote"), end["hanged"])
        self.same("who died", those("is_eliminated", True), end["dead"])
        teams = {"tanner" if t == "neutral" else t for t in body["winning_teams"]}
        self.same("the teams that won", teams, end["teams"])
        self.same("the players who won", those("outcome", "win"), end["winners"])
        final = [seats[i]["final_role"].lower() for i in range(self.size)]
        self.same("the cards on the end board", final, truth.cards)
        steps = body["night_timeline"]["steps"]
        moves = [
            (self.seat_of_id[step["actors"][0]], {self.spot(m["from"]) for m in moved})
            for step in steps
            if (moved := step["moves"])
        ]
        by_the_rules = [(who, {a, b}) for who, a, b in truth.moves]
        self.same("the night's moves on the end board", moves, by_the_rules)
        self.read_phones()

    def spot(self, place):
        if "player_id" in place:
            return ("p", self.seat_of_id[place["player_id"]])
        return ("c", place["center_index"])


@pytest.mark.parametrize("seed", SEEDS)
def test_a_whole_game_goes_by_the_rules(make_night, seed):
    table = Table(make_night, seed)
    try:
        truth = table.judge_the_night(*table.play_the_night())
        table.judge_the_end(truth, table.play_the_vote())
    except AssertionError:
        raise
    except Exception as crash:
        crash.add_note(f"Seed {seed}: the game broke.\n{table.tale()}")
        raise
