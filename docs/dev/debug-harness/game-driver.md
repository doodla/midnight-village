# The game driver

`backend/tools/game_driver.py`: one agent (or a person) drives every player of a game against
the harness backend and checks the outcome against the oracle. For exploratory testing; the
fixed scenarios are the runners' (`contract.md`). Each command prints JSON; a refusal is
printed, not raised.

Start the harness backend (`cd backend && HARNESS_PORT=8001 just harness-serve`); the driver
targets `127.0.0.1:8001` unless `DRIVER_API_BASE=http://127.0.0.1:<port>/api`.

```bash
cd backend
uv run tools/game_driver.py setup --spec tools/specs/<spec>.json   # → game_id + player ids
uv run tools/game_driver.py me            --game <id> --player Alice
uv run tools/game_driver.py ready         --game <id> --player Alice        # the look or ready to vote; --not un-readies
uv run tools/game_driver.py choose        --game <id> --player Alice --picks '[{"player_id": 1061}]'
uv run tools/game_driver.py advance-wave   --game <id>
uv run tools/game_driver.py vote          --game <id> --player Alice --target 1062   # locks; --pick only picks
uv run tools/game_driver.py end-discussion --game <id>
uv run tools/game_driver.py reveal-votes   --game <id>
uv run tools/game_driver.py results        --game <id>
uv run tools/game_driver.py oracle         --game <id>   # the referee's ground truth
uv run tools/game_driver.py fire-timer     --game <id> --key voting
```

`setup` keeps the players' tokens in `backend/.driver/session-<id>.json` (gitignored). The
first player of the spec is the host. Every stage command reads that player's `me` first and
sends its `stage` (and a choose's `chosen`), as the app does.

A spec (`backend/tools/specs/`):

```jsonc
{
  "players": ["Alice", "Bob", "Carol", "Dave", "Eve"],
  "roles":   {"Alice": "Werewolf", "Bob": "Seer", "Carol": "Robber", "Dave": "Villager", "Eve": "Villager"},
  "center":  ["Werewolf", "Troublemaker", "Minion"],
  "timers":  { }   // optional
}
```

- **Every length is 0 unless `timers` says otherwise**, so nothing moves on the clock and the
  driver makes every move; give real values (or use `fire-timer`) to test timing.
- Which picks act for each prompt `kind`: `docs/specs/frontend/first-time-play.md`, "How the server
  reads a `choose`". A
  stage ends by itself once everyone has done their part, so `advance-wave`, `end-discussion`
  and `reveal-votes` are for partial states (after the end they are 409 `wrong_stage`).
- **A hidden-information check is structural**: a player's `me` names roles legitimately
  (`roles_in_game`, their own `your_role`). A leak is another player tied to a role; grepping
  for role names finds the public list.

For a driver agent: vary setups (Doppelganger chains, ties, the Hunter, no Werewolf, timeouts),
probe between moves (a double submit, a stale `stage`, a foreign pick, a vote for yourself, a
vote without `lock`: expect a clean 4xx, never a 500 or a leak), then compare `oracle` and
`results` with the rules and report each discrepancy with its request and answer. Many short
games over one long one.
