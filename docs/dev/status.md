# Status: what is decided, and what waits

Only what the code and GitHub cannot tell you, as of 24 December 2026. A line goes when it is on main or answered.

- Built lately: `git log origin/main`. Being built now, by many sessions side by side:
  `gh api "repos/doodla/midnight-village/pulls?state=open"` and the `claude/loop-*` branches. Known faults: the open issues.
- The server is LIVE: a merge that changes it deploys and migrates the shared database
  (`docs/dev/deploy-vercel.md`). Never roll back below `FLOOR` in `tool/promote_live.py`.

## Decided, not on main yet

- **Extra time**: if somebody still owes a choice when the second night window's clock ends, the night stays open for everybody
  until the last choice is in: 10 seconds more, unless the table sets another length (0 to 60). Not an added wait: it runs only when somebody is late.
- Then: **a card tapped at night but not confirmed counts** when the time ends, as a tapped name does in the vote. Today it is lost.
- Then: **the host moves the game on by hand**, a table setting, off by default: a clock at zero ends nothing;
  when everyone is done the game still goes on by itself.
- **A late friend waits at the door** while a game runs and sits down when the table opens (#567). Then Play again seats them itself,
  so a quick Start cannot leave them out.
- **The host takes a friend off the table**, in the waiting list and on the end board, never during a game; they can sit down again.
- **A new name at the table** (#34): the server's half is on main. **Play again as one deliberate move** (#531).
- **One settings page**, reached from every screen, with the sound switch. Then "Show the code" as a full page, also during a game.
- **Short sounds in the talk**: anyone taps, only that phone plays.
- **A new card for each of the twelve roles.** **The vote slips fall at the reveal.** **The village on the table screen** (#41).
- The plain look (`Dress.plain`) goes.

For every screen: what tells a role or a team shows only while held, except a result right after your own night action;
a tap shows as done only once the server has it; new art only if clearly better than what is drawn now.

## Decided against

A table or people in the pictures; added waits; offering by itself to throw a friend out; the partners' night board without a hold;
a "how to play" page; paid sounds without asking the price; checks against the live server, or a watch of its log;
another look before Shadow paper is good; another app engine while the speed trial is being compared.

## Waits for the owner

- How much character the board gets, and the mark of a vote. One buzz halfway through the night.
- Which short sounds go in; a knock and sheep while waiting (#33); three tries of the tune on a real phone.
- The changes since 29 November on real phones, scanning a code and opening a table link most of all.
- On GitHub: main's ruleset lacks the checks "Android build" and "PR description" (`docs/dev/main-ruleset.json`),
  and `live-server` and `live-app` have no ruleset (`docs/dev/rulesets/`).
- An evening diary: what happened in an evening, kept 30 days for an AI to read, people as letters, never cards, night actions or votes.
  Nothing is recorded before a yes.
- Real-phone numbers, before the branches `perf-server-2` and `cheap-frames` are used or dropped.

Never delete a branch without a yes for its name; `sound-archive` is the ONLY copy of the owner's other tunes and sounds.
