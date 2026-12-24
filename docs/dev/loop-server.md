# The server's improvement loop

Each round, a fresh agent makes one improvement to `backend/`, proves it with a test that failed
before, and leaves here what is open and what the next round must know. Finished rounds (1 to 12):
`git log -- docs/dev/loop-server.md`.

## What the rounds taught

- One number that serves two jobs hides a fault: a silence limit, a beat, a "here" mark. Give each its own.
- "Here" and "gone" both need an end, and a repair must tell done from lost.
- A tap that changes nothing is still a tap: compare and note it before returning early.
- Measure what a browser does; its waits are not its settings (20 s where the app says 10).
- A request on a new connection past a dead one (an envelope without a preflight, a pass-on from the app's name) was built
  and dropped: the live names often share address and certificate, and then the browser puts it on a dead connection too.

## Open, worst first

"Run" was seen happen; "read" is from the code only.

1. **A tap takes about 0.7 s,** 50 ms of it the server's (#268). Idea: one trip, not two (#270).
2. **An older count or "left the table" that lands late stays on the screen.** Read. Idea: number them, like `rev`.
3. **A phone that never opens the game holds the table 40 s beyond its grace period.** Run. Idea: about 20 s at the deal.
4. **A phone that missed a message shows the old stage for 5 to 20 s.** Read. A frame sent at once was tried: it can
   overtake its event.
5. **A deal asks the database 31 times,** 14 with the table locked (`tap_budget.json`).
6. **A line opened while Redis is silent waits up to 8 s** (`group_add` in both apps' consumers). Read; rare.
7. **Two servers can disagree about who is gone:** the grace period is on the instance's clock. Read; small.
8. **A server that stops tidies up few of many phones;** the rest are noticed after 40 s. Read.
9. **A phone with no socket may be told gone later for some cards:** a first window over 40 s, or a late request. Read; rare.
10. **A late "leave", seat, "Play again" mark or Start without `asked` still counts.** Run; rare. Needs a migration and
    the app. The host's "Play again" names no game. Read.
11. **A second, different choose gets the first one's 200** and is not told it was not taken. Read.
12. **"Try again" can still make a second guest or table** (`too_late.py` says when). Idea: an id with the tap, one rule
    with `asked`.
