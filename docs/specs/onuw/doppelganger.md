# One Night Ultimate Werewolf — Doppelganger Specification

The most complex role in ONUW: every interaction she can have with every other role.

## Core Mechanic

1. The Doppelganger wakes **first** (Wave 1), before all other roles
2. She looks at one other player's card (never a center card)
3. She **becomes** that role at once: its team, win conditions and night action
4. If the copied role has a night action, she performs it, at the time below
5. Her physical card stays as "Doppelganger" in front of her: the copy is tracked by the server

## Doppelganger Interaction Matrix

| Copied Role | Team becomes | Follow-up timing | Follow-up action |
|-------------|--------------|------------------|------------------|
| Werewolf | Werewolf | Wave 2, with the Werewolves | See the other Werewolf players |
| Minion | Werewolf | Wave 1, at the end of her phase | See all Werewolf players (thumbs up) |
| Mason | Village | Wave 2, with the Masons | See the other Mason players |
| Seer | Village | Wave 1, immediately | Peek one other player's card OR two center cards |
| Robber | Village, then the stolen card's | Wave 1, immediately | Swap own card with another player's, view new card |
| Troublemaker | Village | Wave 1, immediately | Swap two other players' cards (blind) |
| Drunk | Village, then the center card's | Wave 1, immediately | Swap own card with a center card (blind) |
| Insomniac | Village | Wave 4, after the real Insomniac | Peek own card |
| Villager, Hunter | Village | None | None |
| Tanner | Independent | None | None |

**Immediately** means before any other role wakes. The real Seer, Robber, Troublemaker or Drunk still wakes in Wave 3 and
performs their own action independently, on the state she left.

Her win condition is the copied role's, by the Team Resolution Rule below. What each copy adds:

- **Werewolf:** all Werewolves see each other, her included; the player she copied is a Werewolf too, so both wake.
  If no other Werewolf wakes (both real Werewolf cards are in the center), she is the lone Werewolf and **may** peek one center card.
  If the Doppelganger-as-Werewolf is eliminated, Village wins.
- **Minion:** the Werewolves put their thumbs up (eyes closed) for her, and again for the real Minion in Wave 2.
  They do **not** know there are two Minion-like roles in play. With no Werewolves among players, she wins by the Minion's
  rule (`voting-and-resolution.md`, Minion Special Rules).
- **Mason:** she and every real Mason among the players see each other: two if the other Mason card is in the center, else all three.
  Both real Masons in the center is impossible: she can only copy a player's card.
- **Seer:** she sees the **original** cards, before any Wave 2 or Wave 3 action.
- **Robber:** the player she robbed now has the "Doppelganger" card and she has theirs. If it is a Werewolf card, she is now on the Werewolf team.
- **Troublemaker:** her own card is not affected by the swap she performs.
- **Drunk:** her Doppelganger card goes to the center; she holds a center card and doesn't know what it is, so she doesn't know her team either.
  With no center card tapped, the server swaps for her, as for the real Drunk (`night-phase.md`, Action Optionality).
- **Insomniac:** if the Robber or Troublemaker moved her card in Wave 3, she discovers her new role. This is the only way the Doppelganger can learn she was swapped.
- **Tanner:** whoever holds the Doppelganger card at the end wins **only** if eliminated, independently of other team wins.
- **Hunter:** if the holder of the Doppelganger card is eliminated, the player they voted for is too.
- **Doppelganger:** cannot occur in the base game (there is only one card). In a future expansion: Village, no follow-up, no recursive copying.

The narrator's lines, in the card game. Minion: "If you are now a Minion, keep your eyes open. Otherwise, close them.", then
"Werewolves, put your thumbs away. Doppelganger, close your eyes." Insomniac: "Doppelganger, if you viewed the Insomniac card, wake up and look at your card."

## Team Resolution Rule

**A player's team is always determined by the physical card currently in front of them at the end of the night.** This applies to the Doppelganger the same as any other player.

The Doppelganger card is special: it **becomes** the copied role for all game resolution purposes.
Any player holding it at the end of the night has the team and role of whatever the Doppelganger originally copied.
The copy (`doppelganger_copied_role`) is a property of the **card**, not the player: it follows the card. The server resolves it for:
- **Team determination**
- **Passive abilities** (Hunter's chain-kill, Tanner's win condition)
- **Win condition evaluation**

**Exception:** If the Doppelganger card was never used to peek (e.g., it started in the center and was taken by the Drunk), the card has no copied role and defaults to Village team.

## Doppelganger Swap Interactions

### Doppelganger Is Robbed

If the Robber targets the Doppelganger during Wave 3:
- The Robber takes the "Doppelganger" card and sees "Doppelganger" (the printed card face)
- The Robber's team **matches whatever the Doppelganger copied**: if she copied Werewolf, the Robber is now on the Werewolf team
- The Doppelganger now holds the "Robber" card: her team is **Village**

### Doppelganger Is Troublemaker'd

If the Troublemaker swaps the Doppelganger with another player:
- The Doppelganger's team is that of the card now in front of her, not the copied role's
- The other player now holds the Doppelganger card and has the **copied role's team** (if she copied Werewolf, they are now on the Werewolf team)

### Doppelganger-as-Robber Steals, Then Gets Robbed

1. Wave 1: Doppelganger copies Robber, steals Alice's Werewolf card → Doppelganger has the Werewolf card, Alice has the Doppelganger card (copied role = Robber)
2. Wave 3: Real Robber steals from Doppelganger → Robber has the Werewolf card, Doppelganger has the Robber card
3. Final: Doppelganger (Robber card) → Village team. Robber (Werewolf card) → Werewolf team. Alice (Doppelganger card, copied Robber) → Village team.
