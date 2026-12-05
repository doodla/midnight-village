# One Night Ultimate Werewolf — Spec Index

Comprehensive game specifications for the One Night series by Bezier Games. These specs serve as the authoritative reference for implementing the Midnight Village digital companion app.

## Base Game (v1 Scope)

These specs cover the 12 roles targeted for initial implementation.

| Document | Contents |
|----------|----------|
| [overview.md](overview.md) | Setup, game flow, phases, teams, information architecture |
| [roles.md](roles.md) | All 12 v1 roles — team, wave, action, special rules |
| [night-phase.md](night-phase.md) | Wake order, wave system, action types, timer model, optionality |
| [voting-and-resolution.md](voting-and-resolution.md) | Discussion, voting mechanics, death threshold, win conditions, algorithm |
| [doppelganger.md](doppelganger.md) | Complete Doppelganger interaction matrix for all 12 copied roles |

The reference games (traced from deal to result) are data in `backend/tests/onuw/data/reference_games.json`, their
prose parked in `docs/later/`; ideas for later games are there too, not for building from.

## Series Reference

| Document | Contents |
|----------|----------|
| [recommended-setups.md](recommended-setups.md) | Curated role combinations by player count |
