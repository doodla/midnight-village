# One Night Ultimate Werewolf — Game Overview

## What Is ONUW?

One Night Ultimate Werewolf (ONUW) is a social deduction game for 3–10 players.
Each player receives a secret role card, then a single night phase occurs where some roles perform actions (peeking at cards, swapping cards).
Afterward, players discuss and vote to eliminate one player.
The game lasts about 10 minutes.

**Publisher:** Bezier Games
**Designer:** Ted Alspach

## Components

- **Role cards** — one per player, plus 3 extras placed face-down in the center of the table
- **Role tokens** — placed face-up in the center so all players know which roles are in the game (public information)

## Setup

1. **Select roles.** The host chooses which roles to include. The total number of role cards must equal **player count + 3** (the 3 extras go to the center).
2. **Shuffle and deal.** Shuffle all selected role cards face-down. Deal one to each player. Place the remaining 3 face-down in the center.
3. **Place role tokens.** Place one token for each role in the game face-up in the center. All players can see which roles are potentially in play.
4. **Players peek.** Each player secretly looks at their own card, memorizes it, then places it face-down in front of them, within reach of other players (this enables night swaps).

Decks to start with: [recommended-setups.md](recommended-setups.md).

## Game Flow

```
SETUP → NIGHT → DISCUSSION → VOTING → RESOLUTION
```

### Phase 1: Night

All players close their eyes. Roles are called one at a time in a fixed order.
When a role is called, that player opens their eyes, performs their action (peek, swap, etc.), then closes their eyes.
Roles not in the game are skipped.

**Duration:** ~10 seconds per role. Total night is typically 1–2 minutes.

See [night-phase.md](night-phase.md) for the complete night phase specification.

### Phases 2 to 4: Discussion, Voting, Resolution

All players open their eyes and talk until the timer ends, then vote at the same moment.
Dead players flip their cards face-up (optionally, all players reveal).

The rules of the talk and the vote, who dies and who wins: [voting-and-resolution.md](voting-and-resolution.md).

## Teams

| Team | Goal |
|------|------|
| **Village** | Eliminate at least one Werewolf |
| **Werewolf** | Survive — no Werewolf gets eliminated |
| **Independent (Tanner)** | Get yourself eliminated |

A player's team is determined by the card **currently in front of them** at the end of the night, not the card they started with.
If the Robber steals a Werewolf card, the Robber is now on the Werewolf team.

## V1 Role Set (12 Roles)

Each role's team, night action and number of cards: [roles.md](roles.md).

**Total cards available:** 16 (select player_count + 3 for each game)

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
| Card count | player_count + 3 |
| Masons | Must be used in pairs — cannot include just 1 Mason card |
| Role uniqueness | Most roles have max 1 card; Werewolf has max 2, Villager has max 3, Mason has exactly 0 or 2 |
| Minimum roles | At least player_count + 3 total cards must be selected |

For expansion-specific setup constraints (Alpha Wolf's +4 card count, Center Werewolf card requirement), see [daybreak-overview.md](../../later/daybreak-overview.md).
