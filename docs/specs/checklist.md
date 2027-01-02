# The checklist: what is checked, and when it is finished

The list decides what is checked. A change is played against the rows it can touch and its own
promise; those rows are named before the playing starts, and when they are done the change is
done. The whole list is played on main now and then, row by row.

**How** says who sees a fault: `test` (GitHub runs it on every pull request), `script` (a table of
real browsers, one per player, on a local server; a person starts it) or `eye` (somebody looks at
the pictures). **Checked at** is the last main commit the row was played at by script or eye.

**A fault in none of the rows:** a lost vote or choice, a shown secret, and a game that cannot go
on are always reported, at once. Anything else is one line under "Not on the list", and is not
followed up unless somebody asks for it.

## A. A whole evening, with 3, 6 and 10 players

| | What must be true | How | Checked at | |
|---|---|---|---|---|
| A1 | Scan the code or type it, give a name, and you are at the table. | test `scan_test`, `join_plaque_test`; script; a real camera only by hand | | not yet |
| A2 | The host picks the cards without help. | test `deck_steps_test`, `test_auto_deck`; eye | | not yet |
| A3 | Extra cards go out with one tap. | test; eye | | not yet |
| A4 | Everyone sees their own card and nobody else's. | test `backend/tests/privacy/`, `test_payloads_no_leak`; script | | not yet |
| A5 | Each of the 12 roles can do what its card says. | test `test_referee_games`, `test_reference_games_api`; script | | not yet |
| A6 | A card that is tapped and not confirmed counts when the night ends. | test; script | | not yet |
| A6b | A choice changed before 0:00 counts, also on a slow line and without extra time. | test `picks_sent_test`; script | | not yet |
| A7 | What you learned at night is easy to find again. | test `night_result_opens_test`; eye | | not yet |
| A8 | The talk ends by the clock, or when everyone is ready. | test `test_ready_to_vote`, `test_stage_clock_and_vote_targets`; script | | not yet |
| A9 | At Ready and at the vote everyone sees who is still awaited. | test `waiting_tags_test`, `vote_last_waited_for_test`; eye at ten | | not yet |
| A10 | The votes are counted right, ties too. | test `test_vote_counting`, `test_win_conditions`; script | | not yet |
| A11 | After the last vote no pause looks stuck. | test `results_on_the_line_test`; eye, on film | | not yet |
| A12 | Everyone understands who won, and why. | test `test_reference_games` for what is said; eye for whether it is understood | | not yet |
| A13 | Play again brings everyone into the next game. | test `test_play_again`, `play_again_guest_test`; script | | not yet |
| A14 | When every phone drops, the game waits for them. | test; script | | not yet |
| A15 | A locked phone does not look like "Left". | script and eye | | not yet |
| A16 | The host's phone is gone: another friend can go on. | test `test_host_handover`, `table_host_moves_test`; script | | not yet |
| A17 | A friend who comes late waits at the door and joins the next game. | test `late_friend_test`; script | | not yet |

## B. Every screen, 360 and 412 wide

Screens 01, 01b, 02, 03, 04, 06, 08, 09 and 10 (their rules: `docs/specs/frontend/first-time-play.md`).

| | What must be true | How | Checked at | |
|---|---|---|---|---|
| B1 | What to do is clear without being told. | eye | | not yet |
| B2 | The thing that is new is the biggest. | eye | | not yet |
| B3 | Every name is whole, with ten at the table. | test, the screen sweep (`frontend/test/README.md`) | | not yet |
| B4 | A tap answers at once. | test `taps_land_test`, `table_taps_land_test`; script | | not yet |
| B5 | Nobody waits without need. | test `stage_clock_test`; eye, on film | | not yet |
| B6 | A secret shows on a tap or a hold, and is covered after. | test `night_board_test`, `secret_reads_test`; script | | not yet |
| B7 | Few words, and plain ones. | test `copy_budget_test`; eye | | not yet |
| B8 | It looks like the village, not like an app. | eye | | not yet |

## C. Speed, on a real phone

| | What must be true | How | Checked at | |
|---|---|---|---|---|
| C1 | The 11 moments of `/speed` score 97 or more each, in both its games. | on a phone, by hand | | not yet |

## D. Each change, before it goes live

| | What must be true | How |
|---|---|---|
| D1 | Somebody else has read it. | the review |
| D2 | It was played, if a player can notice it. | script or eye, on the rows it can touch |
| D3 | It is not slower, if it touches a screen. | `/speed` beside main |
| D4 | Every check is green. | GitHub |
| D5 | There is a picture or a film of it for the board. | `just handover`, `just play-through` |

## Not on the list

Seen while playing, one line each.

- A host who keeps pressing where "Vote" was runs on through the end board into the next game.
