# Play a branch with several real phones

`just phones` opens a branch on several Chromium phones (411 x 915, touch) beside bots at one table. You play
it as friends would and report what you saw. Read no code: that is the other reviewer's half.

```bash
just phones up claude/new-end        # READY only once a phone opened the app and the server answered it
just phones up claude/new-end main   # main beside it: `just phones main <command>`
just phones                          # what is up
just phones down                     # what this checkout started; name runs to stop only those
```

In a helper's shell `up` is a job: `just heavy --ask <job>` (PASSED is READY). Cancelled one? `just phones down <run>`. With one run up (`main` aside) commands need no
run name; else `just phones new_end see`. Pictures stay in the temp folder after `down`.

```bash
just phones new A; just phones open A; just phones drawn A; just phones see A   # open the picture with Read
just phones table A; just phones bots CODE Bea Cal   # once A has made a table; 3 players to start
just phones new B; just phones open B /join/CODE
```

| Command | What it does |
|---|---|
| `new B`, `new B nostore`, `close B` | another phone; nostore: a browser that keeps nothing |
| `open B /join/CODE`, `drawn B`, `reload B`, `back B` | an address; wait until the app is drawn |
| `see`, `see A B`, `film A 4 0.25` | phones side by side in one picture; 4 s as a strip with times |
| `tap A x y`, `taps A x y x y`, `press A x y`, `lift A`, `drag A x y x2 y2` | a finger, in the phone's own points: in `see`, phone k (from 0) starts at x = 421k |
| `type A words`, `key A Enter`, `wait 5` | |
| `offline A on`/`off`, `slow A 800`, `clock A 90` | no line; each answer 800 ms late; its clock 90 s ahead from the next reload |
| `who CODE`, `deal 1=Werewolf 2=Seer 3=Mason / Villager Robber Drunk`, `deal chance` | the table (player numbers); the next deals: seats / centre, the cards the table plays |
| `bot Bea stop`/`go`, `botsay Bea` | hold a bot still; what the server tells it |
| `times A` | since the last look: when each message came over its socket, when it stood still. Tells "heard late" from "drew late" |
| `log A` | errors and refused requests since the last look |

Send several commands in one call: a stage's clock runs while you think.
Practice players: hold the word "Players" on the host's table. `deal` takes the numbers `who` gives; with
others the game does not start.

## How to play

- A small ordinary deck, the lengths a table would set. Play what changed, then one whole game.
- Several phones side by side; watch the others while one acts. Is the same thing the same in both places?
- Then the ordinary mishaps: reload, a slow or dropped line, quick taps, back, a second game.
- See it twice, then on `main`, before you call it new.

Report only what you SAW: the steps, the picture, repeated or not, on main or not, and blocks / worth mending /
small. End with what you did not play.

## What this machine gets wrong

- `slow` holds back the answer alone (measured: the request arrives at once) and leaves socket messages on
  time. So the wait after the server acted is about twice that of a real line with this round trip.
- Service workers are blocked: no files are kept, as on a first visit.
- It draws in software: a big change of scene can take longer than on a phone.
- A `main` that several reviewers share needs phone and bot names of your own, and names in `see`;
  whoever started it stops it with a plain `down`.
