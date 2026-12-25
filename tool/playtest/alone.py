"""A card that is only tapped, its button never pressed, as the night runs out (#665): a
whole choice counts by itself, half of one and one taken back do nothing, and nobody is
told a card counts that does not."""

import asyncio
import time

from evenings import EVENINGS, FIVE
from night_ends import to_the_night
from own_taps import ACTS

KINDS = ["Seer", "Robber", "Troublemaker", "Villager", "Drunk"]
# Who taps what and never presses; and each one's card in the morning, by the rules.
TAPS = {
    "whole": (
        {"Seer": ["Eve"], "Robber": ["Ada"], "Troublemaker": ["Ada", "Dan"]},
        # Bea takes Ada's Seer, Ada has the Robber, then Ada and Dan change
        {"Ada": "Villager", "Bea": "Seer", "Cal": "Troublemaker", "Dan": "Robber"},
        ["Middle"],
    ),
    "half": (
        {"Seer": ["Left"], "Robber": ["Ada", "Ada"], "Troublemaker": ["Ada"]},
        {"Ada": "Seer", "Bea": "Robber", "Cal": "Troublemaker", "Dan": "Villager"},
        ["Right"],
    ),
}


async def counts_alone(t, how, early):
    """`early`: tapped this many seconds before the clock is at zero."""
    names = [p.name for p in t.phones]
    roles = dict(zip(names, KINDS, strict=True))
    centre = ["Werewolf", "Insomniac", "Villager"]
    ends = await to_the_night(t, roles, centre, 30)
    taps, morning, drunk = TAPS[how]
    taps = taps | {"Drunk": drunk}
    morning = morning | {"Eve": centre[1 if drunk == ["Middle"] else 2]}

    async def one(p):
        cards = taps.get(roles[p.name], [])
        await asyncio.sleep(max(0, ends - early - 2 * len(cards) - time.time()))
        for card in cards:
            if not await p.pick(card):
                t.fault(f"BENCH? {p.name}: a tap on {card} changed no words")
        tapped = time.time() - ends
        await p.page.screenshot(path=f"{p.folder}/{p.name}-g{p.round}-tapped.png")
        said, seen = [], False
        while time.time() < ends + 40:
            now = [w for w in await p.text() if not w.endswith(" s")][:3]
            if not said or now != said[-1][1]:
                said.append((round(time.time() - ends, 1), now))
            if time.time() > ends + 1 and not seen:
                seen = True
                file = f"{p.folder}/{p.name}-g{p.round}-at-zero.png"
                await p.page.screenshot(path=file)
            if (await t.me(p))["phase"] != "night":
                break
            await asyncio.sleep(0.2)
        over = time.time() - ends
        await p.shot("after the night")
        if await p.says("^Close$"):
            await p.tap("^Close$")
        await p.tap("^My night")
        await asyncio.sleep(1.5)
        await p.shot("my night")
        sent = [
            f"{k[-14:]} {at - ends:+.1f}"
            for at, k, _ in p.heard
            if "/action/" in k and not k.startswith("asked")
        ]
        t.verdicts.append(
            f"{p.name} ({roles[p.name]}) taps {cards}, the last at {tapped:+.1f} s; sent "
            f"{sent}; the night over at {over:+.1f}; said {said}; My night "
            f"{(await p.text())[-5:]}"
        )
        whole = how == "whole" or roles[p.name] == "Drunk"
        told = any("count" in w for _, words in said for w in words)
        if told and not whole:
            t.fault(f"{p.name}: half a choice was said to count")

    await t.every(one)
    truth = {q["user_id"]: q for q in (await t.oracle())["players"]}
    now = {p.name: truth[p.user]["current_role"] for p in t.phones}
    t.verdicts.append(f"the cards in the morning: {now}")
    if now != morning:
        t.fault(f"the cards in the morning are {now}, by the taps {morning}")


ACTS["counts_alone"] = counts_alone
for i, (how, early) in enumerate((("whole", 6), ("half", 6), ("whole", 1.5))):
    EVENINGS[f"counts_alone_{i}"] = {
        "players": FIVE,
        "games": [],
        "tables": ("counts_alone", how, early),
    }
