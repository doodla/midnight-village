# Status: what is decided, and what waits

Printed by `just status` from the open issues labelled `decided` and `ask-owner`: change the issue, never this page.
Close the issue when it is on main or answered.

- Built lately: `git log origin/main`. Being built now, by many sessions side by side:
  `gh api "repos/doodla/midnight-village/pulls?state=open"` and the `claude/loop-*` branches. Known faults: the other open issues.
- The server is LIVE: a merge that changes it deploys and migrates the shared database
  (`docs/dev/deploy-vercel.md`). Never roll back below `FLOOR` in `tool/promote_live.py`.
- Never delete a branch without a yes for its name; `sound-archive` is the ONLY copy of the owner's other tunes and sounds.

## Decided, not on main yet

- **Rerun the cold-read playtest on the real screens** (#12).
- **A late, lost request must not overwrite a newer tap** (#16).
- **Rename yourself while at a table** (#34). The server's half is on main (#561); the app's is not.
- **The first screens as a place: the village** (#41).
- **Play again: the end board goes to the lobby as one deliberate move** (#531).
- **Extra time: at the end of the second night window, the night waits for a choice still owed** (#577).
  It ends the moment the last choice is in, for everybody alike;
  the table sets the longest wait, 0 to 60 seconds, 10 by default.
  Not an added wait: it runs only when somebody is late.
- **A card tapped at night but not confirmed counts when the time ends** (#578). As a tapped name does in the vote. Today it is lost. After the extra time.
- **The host can move the game on by hand** (#579). A table setting, off by default. When on, a clock at zero ends nothing; when everyone is done the game still goes on by itself.
- **Play again seats a friend who waited at the door** (#580).
  The door itself is on main (#567): a friend who comes late waits there and sits down when the table opens.
  A quick Start must not leave them out.
- **The host can take a friend off the table, between games** (#581). In the waiting list and on the end board, never during a game. They can sit down again. The app never offers it by itself.
- **One settings page, reached from every screen** (#582). With the sound switch on it. Then "Show the code": the code and its picture as a full page, also during a game.
- **One place: the whole evening on one board, and the light tells the time** (#583).
  The clock stays a number until played games show that the light is enough.
  The board gets a middle amount of character, no table and no people;
  a vote is a rope.
- **One buzz for everyone halfway through the night** (#584). With a switch. Alike on every phone, never by role: the only exception to "no vibration at night".
- **A knock and sheep while waiting, and eight short sounds in the talk** (#585). Anyone taps a sound in the talk, only that phone plays. Part of #33.
- **"Who's with you?" is every sleeper's button at night** (#586). The same whoever sleeps. It answers with their partners or "No one."
- **An evening diary, kept 30 days for an AI to read** (#587). What happened in an evening. People are letters; never cards, night actions or votes.
- **A new card for each of the twelve roles** (#588). More picture, more to understand. No "how to play" page.
- **The vote slips fall at the reveal** (#589).
- **The plain look goes** (#590). `Dress.plain`: every waiting screen is dressed.
- **The app keeps its engine while the speed trial is compared** (#591).
- **The try on the live server runs once every 10 to 20 commits** (#594). Not after every release, and no release waits for it: nobody plays live yet. No other check runs against the live server.
- **An empty table goes to sleep after 15 minutes without a touch** (#595). One tap wakes it. Never while a game's clock runs.
- **Cards behave like paper in the hand** (#596). Yes in principle; three tests come first.
- **A secret shows on a tap or a hold, and covers itself again** (#598).
  What a player expects to see, such as the result of their own night action, may open by itself.
  The partners never stand on the night board without a tap or a hold.

## Waits for the owner

- **On real phones: a scanned code, a table link, the three tries of the tune** (#592). And numbers from a real phone, before the branches `perf-server-2` and `cheap-frames` are used or dropped.
- **On GitHub: two required checks and the rules for the live branches** (#593).
  Main's ruleset lacks "Android build" and "PR description" (`docs/dev/main-ruleset.json`);
  `live-server` and `live-app` have no ruleset (`docs/dev/rulesets/`).
