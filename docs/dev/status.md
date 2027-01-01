# Status: what is decided, and what waits

Printed by `just status` from the open issues labelled `decided` and `ask-owner`: change the issue, never this page.
Close the issue when all of it is on main, or answered, and run `just status` in the same piece.

- Built lately: `git log origin/main`. Being built now, by many sessions side by side:
  `gh api "repos/doodla/midnight-village/pulls?state=open"` and the `claude/loop-*` branches. Known faults: the other open issues.
- The server is LIVE: a merge that changes it deploys and migrates the shared database
  (`docs/dev/deploy-vercel.md`). Never roll back below `FLOOR` in `tool/promote_live.py`.
- Never delete a branch without a yes for its name; `sound-archive` is the ONLY copy of the owner's other tunes and sounds.

## Decided, not on main yet

- **Rerun the cold-read playtest on the real screens** (#12).
- **A card tapped at night but not confirmed counts when the time ends** (#578). As a tapped name does in the vote. The server's half is on main (#635); a tap is still lost until the app sends it.
- **The host can move the game on by hand** (#579). A table setting, off by default. When on, a clock at zero ends nothing; when everyone is done the game still goes on by itself.
- **Play again seats a friend who waited at the door** (#580).
  The door itself is on main (#567): a friend who comes late waits there and sits down when the table opens.
  A quick Start must not leave them out: the waiting phone asks often for now (#612), until the server seats them itself.
- **The host can take a friend off the table, between games** (#581). In the waiting list and on the end board, never during a game. They can sit down again. The app never offers it by itself.
- **One settings page, reached from every screen** (#582). With the sound switch on it. Then "Show the code": the code and its picture as a full page, also during a game.
- **The bold board: one painted board all evening, and everyone keeps one place on it** (#583).
  The light on it changes with the evening;
  the clock stays a number until played games show that the light is enough.
  The lobby is the same board at dusk; names are pinned on after the cards are dealt.
  No table and no people. A vote is a rope.
  Nothing alive shows in the shared sky during a game;
  the sheep on your own paper (#585) is not the sky.
  It grows on main behind a switch that is off, and goes live whole.
  No new work that only polishes the old board.
- **One buzz for everyone halfway through the night** (#584). With a switch. Alike on every phone, never by role: the only exception to "no vibration at night".
- **A knock while waiting, one sheep at night, and eight short sounds in the talk** (#585).
  One sheep stands on your own paper, bottom left;
  a tap makes it jump over the gap to the center cards, another tap brings it back.
  The same for everybody. A tap in doubt always goes to the card or the name.
  No crows. In the talk anyone taps a sound, only that phone plays (on main, #606).
  The server's half of the knock is on main (#662);
  the app's button is still to come. Part of #33.
- **"Who's with you?" is every sleeper's button at night** (#586).
  The same whoever sleeps. It answers with their partners or "No one." On main (#622);
  still to come: the night waits for that one tap, inside the table's own time.
- **An evening diary, kept 30 days for an AI to read** (#587).
  What happened in an evening. People are letters;
  never cards, night actions or votes. The name page says that notes are kept, with a slip (on main, #614);
  writing the notes is on main too, switched off (#677).
  Each table gets a switch before strangers play.
- **A new card for each of the twelve roles** (#588). More picture, more to understand. No "how to play" page.
- **The vote slips fall at the reveal** (#589).
- **The plain look goes** (#590). `Dress.plain`: every waiting screen is dressed.
- **The app keeps Flutter for now** (#591). No second version is compared with it. The app in Chrome gets faster step by step: each gain is measured, is its own piece, and has a guard that keeps it.
- **An empty table goes to sleep after 15 minutes without a touch** (#595). One tap wakes it. Never while a game's clock runs.
- **Cards behave like paper in the hand** (#596). Yes in principle; three tests come first.
- **A secret shows on a tap or a hold, and covers itself again** (#598).
  What a player expects to see, such as the result of their own night action, may open by itself.
  The partners never stand on the night board without a tap or a hold.
- **A phone may remember its own evenings** (#609). On that phone only, and one tap forgets them. Not the diary (#587).
- **Show the horn on the vote screen once a player has voted** (#674).

## Waits for the owner

- **On real phones: a scanned code, a table link, the three tries of the tune** (#592). And numbers from a real phone, before the branches `perf-server-2` and `cheap-frames` are used or dropped.
- **On GitHub: two required checks and the rules for the live branches** (#593).
  Main's ruleset lacks "Android build" and "PR description" (`docs/dev/main-ruleset.json`);
  `live-server` and `live-app` have no ruleset (`docs/dev/rulesets/`).
