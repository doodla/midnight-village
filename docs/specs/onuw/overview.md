# One Night Ultimate Werewolf — Game Overview

## What Is ONUW?

One Night Ultimate Werewolf (ONUW; Bezier Games, designed by Ted Alspach) is a social deduction game for 3–10 players.
Each player receives a secret role card, then in a single night some roles peek at cards or swap them.
Afterward, players discuss and vote to eliminate one player. The game lasts about 10 minutes.

## Components

- **Role cards** — one per player, plus 3 extras placed face-down in the center of the table
- **Role tokens** — placed face-up in the center so all players know which roles are in the game (public information)

## Setup

1. **Select roles.** The host chooses which roles to include: **player count + 3** cards.
2. **Shuffle and deal** face-down: one card to each player, the remaining 3 to the center.
3. **Place role tokens**, one for each role in the game, face-up in the center.
4. **Players peek.** Each player secretly looks at their own card, memorizes it, then places it face-down in front of them, within reach of other players (this enables night swaps).

First games: the Simple decks in [recommended-setups.md](recommended-setups.md) for 3, 4 and 5 players; from 5 players,
introduce Drunk, Insomniac, Minion, Tanner, Hunter, Mason, Doppelganger as desired.

## Game Flow

```
SETUP → NIGHT → DISCUSSION → VOTING → RESOLUTION
```

- **Night:** eyes closed, roles called one at a time in a fixed order: [night-phase.md](night-phase.md).
- **Discussion, voting, resolution:** [voting-and-resolution.md](voting-and-resolution.md). Once the deaths are known, dead players
  flip their cards face-up. (Optionally, all players reveal.)

## Teams

| Team | Goal |
|------|------|
| **Village** | Eliminate at least one Werewolf |
| **Werewolf** | Survive — no Werewolf gets eliminated |
| **Independent (Tanner)** | Get yourself eliminated |

A player's team is that of the card **in front of them** at the end of the night, not the card they started with.
The 12 roles, their teams and card counts: [roles.md](roles.md).

## Information Architecture

### Public Information (known to all)
- Which roles are in the game (role tokens)
- Number of players
- Number of center cards (always 3)
- Phase transitions and timers
- Vote results (after simultaneous reveal)
- Dead players' revealed cards

### Private Information (known only to the server)
- All card assignments (original and current)
- Center card identities
- Night action log (who did what)
- Each player's current role

### Player-Scoped Information (known to individual players)
- Their original role card (from setup peek)
- Results of their night action (what they saw/learned)
- Their vote choice

**Critical constraint for digital implementation:** The server must never leak private information through API responses, WebSocket events, error messages, or
timing side-channels. Each player's view must be scoped to only what that player legitimately knows.

## Setup Validation Constraints

The following rules must be enforced server-side during game setup (lobby → game start):

| Constraint | Rule |
|------------|------|
| Player count | 3–10 players |
| Card count | exactly player_count + 3 |
| Masons | Must be used in pairs — cannot include just 1 Mason card |
| Role uniqueness | Most roles have max 1 card; Werewolf has max 2, Villager has max 3, Mason has exactly 0 or 2 |

For expansion-specific setup constraints (Alpha Wolf's +4 card count, Center Werewolf card requirement), see [daybreak-overview.md](../../later/daybreak-overview.md).
