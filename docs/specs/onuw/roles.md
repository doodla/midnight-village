# One Night Ultimate Werewolf — Role Specifications

When each role wakes, what is optional and what the server does when time runs out: [night-phase.md](night-phase.md).
Who wins and who dies: [voting-and-resolution.md](voting-and-resolution.md).

| Role | Team | Wave | Action type | Cards |
|------|------|------|-------------|-------|
| Werewolf | Werewolf | 2 | `see_team` | 2 |
| Minion | Werewolf | 2 | `see_team` | 1 |
| Villager | Village | None | `none` | 3 |
| Seer | Village | 3 | `peek_player` OR `peek_center` | 1 |
| Robber | Village (then the stolen card's team) | 3 | `swap_with_player` | 1 |
| Troublemaker | Village | 3 | `swap_others` | 1 |
| Drunk | Village (then the center card's team) | 3 | `swap_with_center` | 1 |
| Insomniac | Village | 4 | `peek_player` (targets self) | 1 |
| Mason | Village | 2 | `see_team` | 2 |
| Hunter | Village | None | `none` (passive ability) | 1 |
| Tanner | Independent (`NEUTRAL` in the code) | None | `none` | 1 |
| Doppelganger | Village (then the copied role's team) | 1 | the copied role's | 1 |

16 cards in all. Villager, Hunter and Tanner never wake and see nothing at night.

## Werewolf Team

### Werewolf

**Night action:** All Werewolves open their eyes at once and see each other: each is shown every other Werewolf player.

**Lone Werewolf rule:** If only one Werewolf is among the players (the other card is in the center), they see an empty list
and **may** look at one center card. This is optional.

**Special rule:** Werewolf cards in the center do **not** count as "Werewolves in play" for win conditions; only player-held ones do.

**Strategy:** Werewolves must lie during discussion. Knowing each other lets them coordinate: often one claims a
village role while the other stays quiet.

### Minion

**Night action:** The Minion opens their eyes; the Werewolves, eyes closed, put their thumbs up.
The Minion sees which players are Werewolves (an empty list if none are among the players).
This is **one-directional**: Werewolves do **not** know who the Minion is.

**Special rules:**
- The Minion wins with the Werewolf team, and has rules of their own when no Werewolf is among the players
  (`voting-and-resolution.md`, Minion Special Rules)
- If the Minion's card is swapped during the night, its new holder did NOT see the Werewolves: the information is tied to the player who woke up, not the card

**Strategy:** Protect the Werewolves: deflect suspicion, make false claims, or act suspicious to draw votes away from them.

## Village Team

### Villager

Pure discussion role with no mechanical advantage. Several can be in one game.

**Strategy:** A "clean" claim: they can truthfully say they are a Villager and saw nothing. Listen for inconsistencies in other players' claims.

### Seer

**Night action:** The Seer chooses **one** of two options, and moves no cards:
- **Option A:** Look at one other player's card (never their own)
- **Option B:** Look at two center cards

**Strategy:** The strongest information role for the village. A player's card gives certainty about one person; center cards
show which roles are NOT in play (or what the Drunk might later swap in).
Claiming Seer is standard but risky: Werewolves will discredit the Seer or counter-claim.

### Robber

**Night action:** The Robber selects one other player, **swaps** their own card with that player's, then **views** the card they just took.

**Special rules:**
- The Robber's team changes to match the new card: rob a Werewolf and they are on the Werewolf team
- The Robber does **not** perform the night action of their new role
- The robbed player now holds the Robber card and does not know it

**Strategy:** The Robber knows their current role. If they robbed a Werewolf, they must decide whether to reveal it:
it helps the village find the Werewolf card, but that card is now their own.

### Troublemaker

**Night action:** The Troublemaker swaps the cards of exactly two distinct **other** players, never their own, and does **not** look at either card.

**Special rules:**
- The Troublemaker's own card, and so their team, is unaffected by the swap
- Neither swapped player knows their card changed

**Strategy:** The Troublemaker creates chaos. Revealing the swap helps the village deduce current roles, but Werewolves may falsely claim Troublemaker.
If a known Werewolf was swapped with a Villager, the former Werewolf is now safe and the former Villager is the new target.

### Drunk

**Night action:** The Drunk swaps their card with one center card and does **not** view the new one. Their original card goes to the center.

**Special rules:**
- The swap is **mandatory**: with no center card tapped at the close, the server makes it (`night-phase.md`, Action Optionality)
- The new card decides their team, but they don't know what it is
- The Insomniac (if also the Drunk after a swap) can discover their new role in Wave 4

**Strategy:** "I was the Drunk, I swapped with a center card, I don't know what I am now" is a strong honest claim.
The Drunk relies on other players' information to work out who they are.

### Insomniac

**Night action:** After all swaps, the Insomniac looks at their own **current** card, and no other, to see if it changed.

**Special rule:** Only useful when Robber and/or Troublemaker are in the game (otherwise the Insomniac always sees "Insomniac").

**Strategy:** Strong self-verifying information. Still "Insomniac": they were not swapped. A different role (e.g., Werewolf):
the Robber or Troublemaker targeted them, and they must decide whether to reveal this.

### Mason

**Night action:** Both Masons open their eyes at once and see each other.
A lone Mason sees no one, and so knows the other Mason card is in the center.

**Special rules:**
- The two Mason cards are always used as a pair (`overview.md`, Setup Validation Constraints)
- A Mason whose card is swapped in Wave 3 is no longer a Mason at the end, but keeps the information from Wave 2
- Masons and Werewolves share a wave but do **not** see each other: they wake in separate calls

**Strategy:** A confirmed mutual alibi is extremely powerful for the village: two Masons who trust each other narrow the suspect pool at once.
Be cautious about revealing too quickly: a Werewolf may claim to be "the other Mason."

### Hunter

**Passive ability:** If the Hunter dies, the player the Hunter **voted for** (not a separate choice) dies too
(`voting-and-resolution.md`, Step 3 and Hunter Special Interactions).

**Strategy:** A deterrent: voting for the Hunter is risky because they take someone with them.
A Hunter who suspects a Werewolf should vote for that Werewolf, so it dies even if the village eliminates the Hunter by mistake.

## Independent

### Tanner

The Tanner wins **only** if they are eliminated, on neither the Village nor the Werewolf team. Their win is evaluated
**independently**: they can win alongside the Village, and their death blocks the Werewolf team's win
(`voting-and-resolution.md`, Win Condition Evaluation).

**Strategy:** The Tanner wants to be voted out: act suspicious, contradict yourself or look like a Werewolf, but not so obviously that players suspect a Tanner.

## Complex

### Doppelganger

**Night action:** The Doppelganger wakes before all other roles, looks at one other player's card and **becomes** that role.
Every copied role, and what happens when her card moves: [doppelganger.md](doppelganger.md).

**Special rule:** The look is **mandatory**: with no other player tapped when the window closes, or confirming none, she is given a seeded look by the server
(`night-phase.md`); a follow-up then times out as its role does.

**Strategy:** The most complex role: she knows one player's role for certain, plus whatever her copied action reveals.
The challenge is sharing it without helping the Werewolves.
