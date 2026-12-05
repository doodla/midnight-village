# First-time play: teach once, say little

How the app teaches a first-time player, and what every screen says. It wins over the mocks; `docs/specs/onuw/`
wins over it. Sections 7 and 8 override the text above them.

## 1. Copy rules

1. **How words are counted.**
   - Split visible text on whitespace. A word is any piece that contains a letter. "Cleo's" and "don't" are one word each.
   - Exempt: template placeholders such as `{name}`, `{role}` and `{pos}`; the 12 role names and their plurals; "Midnight Village"; the table code; digits; glyphs.
   - A held face counts together with the screen under it.
   - A system banner (the errors table in §3) has its own budget of 6 words, including its button, and is not counted with the screen's words.
   - Screen-reader labels are not counted, but must be 8 words or fewer.
2. **Say little, and say when you say more.** A screen has no fixed number of words.
   A change that adds words a player reads says why, under "Words added" in its pull request (`tool/words_added.py`
   holds it; `just handover` prints the line). Fewer words, or the same number, needs nothing.
3. **Headlines.** One headline per screen, at most 5 words.
4. **Buttons.**
   - A button label is 1 to 3 words: a verb, naming the person or card when there is one.
     A night button says what will happen with the picks ("See Cleo", "Swap Ana, Ben"), and a pass button is true for its role (rule 11).
   - A disabled button that is waiting for input names what is missing ("Pick a name", "Need 3 players", "Add 2 cards").
   - A locked main button says what unlocks it:
     04's "Ready" is "Look first" until the card has been looked at, then "Ready".
     The night board's Choose waits for a whole pick ("Choose a card", "Choose 1 more").
     "Done" and "Ready to vote" are never locked.
   - After the action, the button shows the state in one word and stays disabled: "Chosen", "Ready ✓".
5. **Where rules are stated.** Rules appear only in the role text (cards and 03b) and on the night face of "You". Every other screen states facts only, for example "Nobody got 2 or more votes."
6. **Gestures are never explained in text.** The only exception is the one-word cue "Hold".
7. **Reading floor.**
   - 14 px minimum, at text scale 1.0, for anything a player must read in order to act (body, buttons at 15, names at 16;
     the owner, 23 November 2026: "Tight sizes, but keep the serif names").
   - 12 px minimum for small labels: captions under cards and tokens, tags, badges.
   - Contrast of at least 4.5:1; words that say something true or are read to follow the game
     ("✓ Nothing to do", every count, a quiet "Leave") in full ink, not the quiet one
     (playtest, 21 November 2026: "small and pale").
     Counts are set a step larger than body text (15, bold).
   - No uppercase, letter-spaced micro-labels on player screens.
   - `just screens 390 strict` fails on any breach.
8. **No naming in progress.** No copy names a player in connection with presence, progress, readiness, or a vote before the count.
   Progress is shown as "{d} of {n}" with plain pips:
   no tokens, no names.
9. **Sentences and banned text.**
   - At most 8 words per sentence.
   - No "!", "please", "Are you sure" or "you can".
   - The only question in the app is "Who dies today?".
   - Banned: the mocks' old text and the plumbing words ("server", "error", "loading"): `banned` in
     `frontend/test/design_system/copy/copy_rules.dart`.
10. **Amber.**
    - One amber fill per screen, and it is always the primary button. Nothing else in the UI is amber; art is exempt.
    - On day grounds the amber button gets a 2 px ink outline, because amber on dawn grey is 1.55:1.
    - A selection is shown by lift plus an outline: bone on night grounds, ink on day grounds (bone on bone rows is invisible).
    - Disabled buttons are outlined and have no fill.
11. **Which, how many, where** (issue 37: "See 1 or 2 cards is ambiguous").
    A reviewer applies this to every night title, button and pass.
    Cover the face of "You" and read the title together with the labels on the board:
    can the player say which cards, how many, and from where, in words a card or label on the board also carries?
    - The board's words: a player's name (so "player"), "You", "Center", "Left", "Middle", "Right", the Seer's three labels
      ("1 player", "or", "2 center cards"), and the game's own nouns "card" and "role" (a held face names a role).
    - A title fails if it uses a word no card or label shows ("table", "deck", "pile"), or if the role may pick two kinds of card and neither the title nor the
      board's labels name both ("See 1 or 2 cards": which cards?).
      A title may leave the which, how many and where to the board when the board says them where the cards are:
      the Seer's does ("Look at cards", with "1 player" over the seats, a rule with "or" and "2 center cards" on the strip).
    - The screen carries what it can before a word does (the dimming, section 3).
    - A pass button must be true for its role.
      "Keep my card" is the Robber's alone (the one role whose pass leaves their card where it was).
      A Drunk who passes is still swapped, so his says "Choose for me".
      Every other actor's says "Skip".

## 2. The teach-once cues

**Storage.** Each learned cue is stored with `shared_preferences` (localStorage on the web) under the key `mv.learned.v1.<id>`, value `"1"`.

**Cue versus gate.** A cue is animation plus the word "Hold", and it is taught once. A gate is a game rule ("the exit stays locked until the thing is done") and applies in every game, on every phone.

**Tapping a locked gate** replays that screen's cue for 3 s on any device (a newcomer on a phone that has learned).
A cue never adds waiting time.

**HoldToReveal timing.**
- The face shows 120 ms after the press and hides on release; no cap (section 8).
- A reveal counts once it has been visible for at least 0.8 s.
- A tap is never a reveal (a tap on "You" picks at once). The path without a hold is the accessible activate below.

**A held face** (04, "You" on 06, 08's My night) is drawn above the touch point, never under the thumb; faces are a
similar size (section 8). When a face has several pages, each new hold shows the next page, with page dots.
Every phone has a face at the same moment, so a held thumb only means "looking".

| Cue (`id`) | First appears | What the player sees | Words | Unlocks | Learned when | Later games |
|---|---|---|---|---|---|---|
| `hold` | 04, the moment of the deal | A plain ring on the face-down card, "Hold" in it at 20 px, breathes (bone colour, scale 1.00 to 1.06, 1.4 s loop); while the card is held the ring fills, in the 0.8 s a reveal takes to count (no thumbprint). Taught once: the same ring is on "You" on 06 only on a device that has never held a face | "Hold" | "Ready" turns amber after a 0.8 s reveal | The first 0.8 s reveal on any face | Nothing: the card is a card |
| `night_choose` | 06, the first window of the first game | When the board opens, each card lifts 8 px in a single left-to-right wave (120 ms each, 90 ms stagger) | none | — | The first successful `choose` | No wave |
| `vote_lock` | 09, the first vote | The rows nudge 6 px in a single wave | none | — | The first successful lock | No wave |

Hidden-information analysis for the cues:
- `hold` and `night_choose` appear on every phone at the same time.
- Whether a cue shows depends on the device's history, never on the role.
- `vote_lock` is a public stage, so the cue there reveals nothing.

**Accessibility.**
- When `MediaQuery.accessibleNavigation` is on, each face is a button labelled "{target}, hidden.
  Activate to show." Activating it shows the face until it is activated again, reads it aloud, and counts as learned.
- Face text is left out of semantics except on that explicit activation.
- Night cards and vote rows are selectable buttons labelled with a name, "You", "Left", "Middle" or "Right". The board's spoken headline is its title: the prompt's (section 8, accepted tells).
- Reduce motion: the ring, the wave, the count flip and the timeline animation become static or instant.
- With large text the board's words grow to 1.3 times and its button's to 1.6;
  names are never cut (they wrap between words, or the board takes fewer cards to a row).
  Faces cap their own text scale at 1.6.

## 3. Screens

The words are not quoted here: a copy key in backticks (`TalkCopy.readyToVote`) stands for them, and the code
(`frontend/lib/design_system/copy/`, read on one page with `just copy-page`) is their one home.
This section says what each is for, when it shows and the rule behind it.
`tool/copy_page.py --check-spec` fails on a key that does not exist and on a quote that repeats a key's words.
Words with no key (a pass line, an owner's quote, a removed line) stay in quotes.

### The night, second by second

Shared rules for every phone at night:
- Each phone draws the board from the player list in seat order (its own seat captioned `NightCopy.you`), followed by `NightCopy.left`, `NightCopy.middle`,
  `NightCopy.right` (a spoken card's name is the same).
  It never draws from `valid_targets`.
- A tap shorter than 120 ms toggles a pick. You can pick up to 2 cards; a third tap replaces the oldest; tapping a chosen card unchooses it.
- Nothing flashes, nothing is refused, and there is no haptic or sound.
- Every request and response is the same for every role, as shown in the tables.

**Look stage** (window 0, `card_look_seconds` 30)

| Moment | What every phone shows | Held face | What the phone sends |
|---|---|---|---|
| Deal commits | 04: a face-down card, `CardCopy.headline`, `CardCopy.readyLocked` locked, pips (`CommonCopy.progress`, at none) | Role text, no cap | Opening event, then `GET /me` |
| A 0.8 s reveal | `CardCopy.ready` turns amber | same | nothing |
| Ready tapped | `CommonCopy.readyDone` (disabled); the pips update on every phone | same | `POST ready {true}` |
| Everyone present is ready, or the 30 s backstop fires | Every phone goes to 06 in the same broadcast. A phone still unrevealed goes too; the role text is on its `NightCopy.you` face. | — | `GET /me` |

**Window 1** (only when the Doppelganger card is in the deck, dealt or in the center; fixed length, Copy = 15 s)

| Moment | What every phone shows | Held face of `NightCopy.you` | What the phone sends |
|---|---|---|---|
| Opens | 06: `CommonCopy.nightTitle`, the board, Choose locked, clock banner | The dealt role name, then the instruction. Doppelganger: `NightCopy.doppelgangerLook`. Everyone else: `NightCopy.noChoice` (section 8) | `GET /me` |
| A whole pick | Choose says what will happen: `NightCopy.see`, `NightCopy.swap`, `NightCopy.copyCard`, or the role's pass (`NightCopy.skip`) when only `NightCopy.you` is picked | same | nothing |
| Choose | The picks clear and Choose locks at once (section 7); the Doppelganger's board re-arms when her result arrives (section 8) | Doppelganger, once her result arrives: `NightCopy.copied`, the copied role's portrait, then its window-1 instruction or `NightCopy.noChoice`. Everyone else: unchanged | `POST choose {picks}` → the same 200 for everyone |
| The Doppelganger's second Choose | The picks stay lifted; the button reads `NightCopy.chosen` | unchanged | `POST choose {picks}` → the same 200 |
| Fixed deadline | Every phone goes to the window-2 board at the same moment. No 07 appears in window 1. | — | `GET /me` |

**Window 2** (always runs; closes when every present phone with a choice has chosen once (section 8), but no sooner than the table's minimum; otherwise at the deadline)

| Moment | What every phone shows | Held face of `NightCopy.you` | What the phone sends |
|---|---|---|---|
| Opens | A fresh board, Choose locked | Page 1: the role name and the instruction; for a role told a team, the team as the end board's cards first and the role small under it (section 3, "Where the team shows"). Page 2, on every phone whenever window 1 ran: the window-1 result (Doppelganger: `NightCopy.copied` plus her follow-up result; everyone else: `NightCopy.slept`) | `GET /me` |
| Taps, Choose | As in window 1, then `NightCopy.chosen` with the picks lifted. The board stays. | same | one `POST choose` → the same 200 for everyone |
| Window closes | Every phone goes to 08 (section 7) | — | `GET /me` |
| Timeout with no Choose | The same transition | — | nothing; the server applies the timeout (a Drunk gets the seeded swap) |

**Drops and missed closes**

| Moment | That phone | Every other phone | Sends |
|---|---|---|---|
| Socket lost | While its reads fail, the lantern goes out | No change, no name. The server waits up to 25 s grace for this phone, whatever its role. | — |
| Back inside the same window | The same screen. Picks are kept while the app stays open. | — | `GET /me` |
| Back after a close | The current phase (on 08, My night sealed until held). In results phase it lands on the end board, settled (the reveal plays only for a phone in the game as the results came). | — | `GET /me` |
| Missed the close event | 2 s after the local deadline it fetches, then follows the phase | — | `GET /me` |

**How the server reads a `choose`.** It takes the first valid action in tap order. `NightCopy.you` is never a valid target.

| Prompt | The pick means |
|---|---|
| Seer | The first two picks are both center cards → look at both. Otherwise, the first other player → look at that card. Otherwise → skip. |
| Robber | The first other player → swap. Otherwise → skip. |
| Troublemaker | The first two picks are two other players → swap them. Otherwise → skip. |
| Drunk | The first center card → swap. Otherwise → the server's seeded swap. |
| Lone Werewolf | The first center card → look. Otherwise → skip. |
| Doppelganger's look | The first other player → copy. Otherwise → the server's seeded look. |
| Doppelganger follow-up | As the copied role. A follow-up with no choice runs automatically. |
| No choice | Sleep. |

**Trade-off.** A pick that holds no valid action for your role does nothing, and My night says so (`SawCopy.didNothing`).
A Drunk who keeps their card is still swapped, and a Doppelganger still copies, as the rules require.

### Night instructions (face of `NightCopy.you`)

| Prompt | Line |
|---|---|
| No choice | `NightCopy.noChoice` (section 8: a phone with nothing to choose is asked nothing, `NightCopy.nothingToDo` quiet where the button was) |
| Seer | `NightCopy.seer` (cold read: "1 card" did not say whose) |
| Robber | `NightCopy.robber` |
| Troublemaker | `NightCopy.troublemaker` |
| Drunk | `NightCopy.drunk` |
| Lone Werewolf | `NightCopy.loneWerewolf` |
| Doppelganger's look | `NightCopy.doppelgangerLook` (agrees with her title) |

**The board's title** (06's headline, two lines of room on every phone) is the prompt's:
the role's night line in a few words on a phone with a choice, `CommonCopy.nightTitle` on a sleeper's.
Seer `NightCopy.seerTitle` (her board says the rest, below);
Robber `NightCopy.robberTitle`; Troublemaker `NightCopy.troublemakerTitle`;
Drunk `NightCopy.drunkTitle`; Lone Werewolf `NightCopy.loneWerewolfTitle` (its `NightCopy.skip` carries the "may");
Doppelganger's look `NightCopy.doppelgangerTitle`.
Each passes rule 11 in section 1. The face of `NightCopy.you` says the rest.

**The Seer's board names her two kinds of pick where they are** (the owner's choice, 22 November 2026):
`NightCopy.seerSeats` above the seats, a thin rule with `NightCopy.seerOr` between the seats and the table's cards, and `NightCopy.seerCenter` on the strip in
place of `NightCopy.centerLabel`; the same buttons.
The board's geometry is the same for every role:
every board keeps the room for these words and leaves it empty (`BoardLayout.seatLabelRoom`, `ruleRoom`), so no
card sits elsewhere on any phone; every tap target stays over the 48 px floor (`board_sweep_test.dart`).
The Seer's two extra labels are an accepted tell (her title already told).

**The board shows what can be picked** (issue 37).
**The board is identical for every role until the first tap:
nothing is dimmed.** Once a pick has begun, a card that cannot join it is dimmed (the card back and token; its name stays in full ink), read from the prompt's
`shapes` only, and a tap on a dimmed card still switches the pick
(a screen reader hears `NightCopy.switchesPick`: dimmed here is not switched off, as it is on the vote's locked rows).
The strip of the table's three cards carries the word `NightCopy.centerLabel`.

| Prompt | At the start | After the first pick |
|---|---|---|
| Robber, Doppelganger's look | Nothing dims | One player: the center and the other players dim |
| Troublemaker | Nothing dims | One player: the center dims; two: the other players dim too |
| Drunk, lone Werewolf | Nothing dims | One center card: the players and the other two center cards dim |
| Seer | Nothing dims | One player: everything else dims. One center card: the players dim, the other two center cards stay lit. Two: the third dims too |
| A phone with nothing to choose | Nothing dims | Nothing dims |

`NightCopy.you` is never dimmed, and picking `NightCopy.you` alone leaves the board as at the start.
The layout is the same for every role (section 8).

**A kind or shape the server adds later never throws in a player's hand**:
an unknown prompt `kind` is the plain generic board (`NightCopy.chooseNone`, then `NightCopy.choose` or `NightCopy.skip`), an unknown `shape` is left out
(a prompt left with none takes any one card), and each is logged.

**The title has room for two lines at the full title size** on every board, the same height whatever the role, with the seconds level with its first line;
it wraps between words and is set smaller only if two lines are not enough
(a title is never drawn under 0.8 of the title size at 360 wide: `board_sweep_test.dart`).

| Prompt | Button with the picks whole | Pass (`NightCopy.you` alone) |
|---|---|---|
| Seer | `NightCopy.see` | `NightCopy.skip` |
| Robber | `NightCopy.swapWith` | `NightCopy.keep` |
| Troublemaker | `NightCopy.swap` | `NightCopy.skip` |
| Drunk | `NightCopy.swapWith` | `NightCopy.chooseForMe` |
| Lone Werewolf | `NightCopy.see` | `NightCopy.skip` |
| Doppelganger's look (and a follow-up, as the copied role) | `NightCopy.copyCard` | `NightCopy.skip` |

A name is never cut: if two long names do not fit on one line (two long names in `NightCopy.swap`, at 320 wide), the label wraps between words onto two lines,
then is set smaller; the board takes the height.

### Role text (single source for the 04 face, 03b and the role name on faces)

Every role entry is laid out as (owner, 24 November 2026: "I'd like the copy updated with different formatting so it's easier to parse"):
the tag above the name; then rows, each a small label (`DeckCopy.night`, the Hunter's `DeckCopy.vote`, `RoleCopy.winsLabel`) in a column of its own beside short
lines, one line per case; then, after more room and across the whole width, the shared line `RoleCopy.shared`, a rule
of the game rather than of the role.
Where the lines' column would be too narrow for its words (a small phone at large text), each label sits above its lines.
Form parts them, not words: no role has more words than before.

**Tag** (owner, 24 November 2026: "There's a double label as well."):
a team's tag beside a role's name never repeats the name:
the Werewolf team's is `RoleCopy.werewolfTeam` (red: the Werewolf and the Minion), the Village's `RoleCopy.village`, the Tanner's `RoleCopy.alone`, the
Doppelganger's `RoleCopy.copies`.

Village lines (the Wins column): `RoleCopy.villageWins` / `RoleCopy.villageNoWerewolf`.

| Role | Tag | Night | Wins | Total words |
|---|---|---|---|---|
| Werewolf | `RoleCopy.werewolfTeam` | `RoleCopy.werewolfNight` / `RoleCopy.werewolfAlone` | `RoleCopy.werewolfWins` | 21 |
| Minion | `RoleCopy.werewolfTeam` | `RoleCopy.minionNight` / `RoleCopy.minionUnseen` | `RoleCopy.minionWins` / `RoleCopy.minionNoWerewolf` | 26 |
| Mason | `RoleCopy.village` | `RoleCopy.masonNight` | Village lines | 17 |
| Seer | `RoleCopy.village` | `RoleCopy.seerNight` | Village lines | 20 |
| Robber | `RoleCopy.village` | `RoleCopy.robberNight` | Village lines | 22 |
| Troublemaker | `RoleCopy.village` | `RoleCopy.troublemakerNight` | Village lines | 20 |
| Drunk | `RoleCopy.village` | `RoleCopy.drunkNight` | Village lines | 21 |
| Insomniac | `RoleCopy.village` | `RoleCopy.insomniacNight` | Village lines | 20 |
| Hunter | `RoleCopy.village` | `RoleCopy.sleep`, then a `DeckCopy.vote` row: `RoleCopy.hunterVote` | Village lines | 21 |
| Villager | `RoleCopy.village` | `RoleCopy.sleep` | Village lines | 15 |
| Tanner | `RoleCopy.alone` | `RoleCopy.sleep` | `RoleCopy.tannerWins` | 11 |
| Doppelganger | `RoleCopy.copies` | `RoleCopy.doppelgangerNight` | `RoleCopy.doppelgangerWins` | 21 |

**Team tags** on the end board come from the server's `team`:
`village` → `RoleCopy.village`, `werewolf` → the Werewolf role's name (`RoleCopy.werewolfTeam` beside a role's name), `neutral` → `RoleCopy.alone`.

**Where the team shows** (#341): the other Werewolves, the Minion's Werewolves and the other Mason are told when that role wakes, on the held
`NightCopy.you`, and again at dawn, in the past, in My night's picture story (`NightStoryCopy.werewolves`). So these role texts say "See", not "At dawn".
On the held face the team is the main thing, as the end board's role cards (owner: "Better off being the role cards as they show on the end screen. It's more familiar."):
a one-word label (`NightCopy.werewolves`, `NightCopy.masons`) over one end-board card (`BoardCard`) per other member, their name on top and the team's role on its strip.
The viewer has no card of their own (their small role row below names them); the Minion is never among her Werewolves, and her row says Minion.
Nobody to show reads in the present, no card: a lone Werewolf or Mason `NightCopy.onlyYou`, a Minion with no Werewolves `NightCopy.noOne`.
The role's portrait and name shrink to one small row under the team; a sleeper's team face has no `NightCopy.noChoice`
(`NightCopy.nothingToDo` in the button's place says it). A Doppelganger who copied one of these sees the same. A screen reader hears `SpokenCopy.team`.
A lone Werewolf's center look is at night ("Alone at night").

**Where I chose brevity over precision** (each string was checked against `roles.md` and `voting-and-resolution.md`):
1. "You are your last card": for a Doppelganger card, "your card" means the role she copied. Her own line says this.
2. Doppelganger "Act as that role": a copied Werewolf, Mason or Insomniac acts later, not at once.
3. Minion: with no Werewolf player, `voting-and-resolution.md` (Minion special rules) has the Minion win when a player other than the Minion and the Tanner
   dies, and lose when the Tanner dies; "another dies, not the Tanner" says that ("another": not you).
4. Hunter "your pick": an unlocked pick counts too (contract amendment), so "pick" is exact. It is under `DeckCopy.vote`, not `DeckCopy.night`: the Hunter sleeps; his rule acts at the vote.
5. Insomniac "At dawn": this is the end of window 2.
6. Robber and Drunk carry the Village line, because the shared line covers their change of team.

### 07 faces (and the window pages in 08)

Every face has exactly one portrait slot and at most 2 lines.
Each line is a fact of the night, in the past:
what this phone saw or did then, never what a card is now, since cards move after a look
(playtest, 21 November 2026: "Cleo's card: Werewolf." read at the talk as Cleo's card today).
The Insomniac's is the one line still true at the talk:
she looks last.

| Result | Portrait | Text |
|---|---|---|
| Seer, player | That card | `SawCopy.seerPlayer` |
| Seer, center | The first card | `SawCopy.seerCenter`: the server names each card's place (`center_indices`, contract third amendment) |
| Robber | The new card | `SawCopy.robbed` |
| Insomniac | Her card | `SawCopy.newCard` |
| Troublemaker | Moon | `SawCopy.swapped` |
| Drunk (chosen or seeded) | Moon | `SawCopy.drunk` |
| Werewolves | Werewolf | `SawCopy.werewolves` |
| Lone Werewolf | Werewolf | `SawCopy.onlyYou` plus `SawCopy.centerLook` if it looked |
| Minion | Minion | `SawCopy.werewolves` or `SawCopy.noWerewolves` |
| Masons | Mason | `SawCopy.masons` or `SawCopy.onlyYou` |
| No choice, or timeout | Moon | `NightCopy.slept` |
| Chose, nothing happened (the viewer's own `skip`, marked `nothing_chosen`; a Drunk's server-made swap and a lone Werewolf who looked at nothing keep their own rows) | Moon | `SawCopy.didNothing` |

### Per-screen sheet

**01 Join**
- **One thing / loudest:** type a name; the empty name field, focused.
- **Locked until:** both ways in lead to the name until one is entered (the scan glyph is the one exception, below);
  the amber plaque stays amber (one plaque, below).
  None of them looks dead:
  a tap on `JoinCopy.startTable` or `JoinCopy.joinTable` with no name takes the cursor to the name field and gives it a short shake
  (reduced motion: a colour flash). A locked amber `JoinCopy.join` (from a link, or with the code typed) is never silent:
  a tap on it takes the cursor to the empty name field, or to the code field when only the code is missing.
- **One plaque:** exactly one amber plaque at any moment. While the code field holds a whole code (typed, scanned, or the link's) it is `JoinCopy.join` and
  `JoinCopy.startTable` is a small bone scrap;
  otherwise it is `JoinCopy.startTable`, and `JoinCopy.joinTable` is a bone scrap (closed) or, beside a code not yet whole, Join in the locked form saying
  `JoinCopy.codeHint` (a tap takes the cursor to the name, then the code).
  The buttons keep their places when it flips:
  only the paper changes. With no name the plaque is still amber;
  a tap leads to the name (never a dead button).
- **Copy:** hint `JoinCopy.nameHint`; `JoinCopy.startTable` and `JoinCopy.joinTable` (one of them the amber plaque, above).
  `JoinCopy.joinTable` opens a hint `JoinCopy.codeHint` and an amber `JoinCopy.join`.
  Body text at 16 px: `JoinCopy.online` and `JoinCopy.lastWon` / `JoinCopy.lastLost`.
- **Removed:** the prefilled "Ana". The amber `JoinCopy.startTable`. The tagline. The footer.
- **States:**
  - Opened from a link: the name field and an amber `JoinCopy.join` (3 words).
  - The name is prefilled only from this device's own guest account.
  - The opening draws the village and title where 01 does; a keyboard leaving no room hides the title.
  - The scan action:
    a glyph beside `JoinCopy.joinTable` (and beside the code field once it is open), an outlined square of the buttons' height, no word, `ScanCopy.scan` to a
    screen reader. It is not locked by an empty name (scanning is the natural first move for a guest told "scan to join"):
    the name is asked for after the scan if it is empty.
    It is not offered on a table's link (that already names the table).
  - The words on 01 are unchanged.
  - The app's download: in an Android browser only
    (the web build on Android; never inside the Android app, on iOS or a desktop, and on no other screen), one quiet link `JoinCopy.getApp` on the
    `JoinCopy.online` row, right-aligned (alone on that row, right-aligned, when the line is absent):
    dimmed bone, underlined, the same size and face as that line, never amber and never louder than the dimmed buttons, 48 to touch.
    It opens `/app`, which the host sends on to the Android file (`docs/dev/deploy-vercel.md`, "Android app download").
    No banner, no dialog, no other words. In that browser 01 is (its own allowance in `screen_states.dart`, as the practice states have).
- **Pass:** "Type my name."

**01b Scan** (the camera 01's scan action opens; a place of 01 with its own Back rule: Back, the glyph or the phone's, closes it to 01, as it was)
- **One thing / loudest:** the camera, in a paper window with the viewfinder's four corners, the village faint behind the empty upper half; nothing to read while it looks.
- **Copy:** none while it looks (a Back glyph; a light glyph where the camera has one: Android; the web has none).
  Where the camera cannot be used (permission refused, no camera, a page that may not use one):
  the window shows a shuttered window cut from paper (the camera is off), one line `ScanCopy.cameraOff`, and an amber `ScanCopy.typeCode`, which closes the
  scanner and opens 01's code field, focused.
  Screen reader: `ScanCopy.scan`, `ScanCopy.looking`, `ScanCopy.back`, `ScanCopy.light`.
- **Reads:** a table's link (`<origin>/join/<code>`, any origin) or a bare code, in any case and with spaces, in the server's alphabet and length
  (six of the capitals and digits without 0, O, I, 1 and L).
  Anything else is ignored, silently. The camera is never touched before the tap and stops the moment the screen leaves
  (a code read, Back, the app moving on or to the background).
- **A code read:** the camera stops, the code stands in the window at once (no fade through an empty window) and the corners snap in round it, and the join
  starts the same frame, by the same path as typing the code (no beat is waited out).
  With no name typed yet, 01 is back with the code in its field and the name field asking.
  A refused join leaves the scanner for 01 with its banner and the code still in its field (a typed join the same).
  The scanner belongs to the 01 that opened it:
  leaving 01 ends it, and the camera starts only on a tap, never when 01 is built.
- **Pass:** "Type the code."

**02 Table**
- **One thing / loudest (host):** guests scan.
  Loudest is the QR code for `/join/{code}`.
  Two blocks: the QR code with `TableCopy.scan` on it (its label only), and, past a hairline, the code with its own label `JoinCopy.codeHint` (01's word for it)
  and Share. An app build that knows no web address has no QR code:
  no `TableCopy.scan`, the code block alone.
- **Locked until:** `TableCopy.start`
  (the owner, 23 November 2026: "Just say 'Start the game' or whatever") unlocks
  exactly when the server says the deal would go (`deal.ok`).
  Until then the one main button says what to do and a tap does it, never the same words dimmed, the reasons in the order the host can act on them:
  `TableCopy.needPlayers` at an open table under three and `TableCopy.needMore` at a table set for a number with {n} places empty
  (outlined; a tap shares the table's link; the number always the phone's current one), then, when the deck holds the wrong number of cards, `DeckCopy.addCard`
  / `DeckCopy.removeCards` (amber; a tap opens 03; the server's current `need`).
  Players come before the deck: a host alone with a big deck reads `TableCopy.needPlayers`.
  A refusal the phone cannot name leaves it live:
  the deal's own answer says why. While this phone's own change is on its way (under a second) it keeps `TableCopy.start`, outlined.
- **Copy (host):** `TableCopy.scan` (the QR code's label);
  `JoinCopy.codeHint` (the code's); quiet `TableCopy.share` (a glyph);
  at a number `TableCopy.seated` with a small empty circle for each place not taken (one wrapping line, so the deck and Leave stay in view), above the rows;
  with 3 or more here but fewer than the number, `TableCopy.playWith`
  (one tap sets the number to who is here; with a deck of the host's own, the tap opens 03 with its count showing, never throwing the deck away);
  the set-up: the deck chip, `DeckCopy.talk` with its length, every role in the deck face up with count badges in the deck builder's order, in balanced lines
  (no card alone on a line); a deck that does not fit is said once, by the one main button (`DeckCopy.addCard`, `DeckCopy.removeCards`), with no second count on
  02, and `TableCopy.editDeck` is hidden then (one way in);
  otherwise quiet `TableCopy.editDeck`; amber `TableCopy.start`, or `TableCopy.needPlayers`, `TableCopy.needMore` or the deck's fix (above);
  a quiet `CommonCopy.leave` at the main button's side, left of it (it asks first);
  `CommonCopy.leave` shows it is on its way at once.
- **Copy (guest):** `TableCopy.hostDeals`;
  the same card, the same `TableCopy.seated` and empty places, the same set-up face up (a tap or a hold on a role reads it);
  quiet `CommonCopy.leave`. Waiting is said by the shape, not a sentence:
  `TableCopy.hostDeals` at the headline size (32), `CommonCopy.leave` a quiet
  underlined word right under the set-up (not alone at the foot of an empty screen), no outlined button.
- **The deck is always face up** (owner, 21 November 2026: "everybody should see what characters have been selected"):
  the roles the table would deal, for host and guests, in every state;
  no card arithmetic on 02 for a guest, and the host's one button says `DeckCopy.addCard` / `DeckCopy.removeCards` when the deck is off.
- **Removed:** "Table code", "At the table", "5 players", "Host · You", "8 cards", "x2", "Change".
- **States:**
  - Your own row has a thicker outline.
  - A dropped member's token dims to 40%, with no words.
  - After a host handover, that phone switches to the host layout, with no words.
  - A practice player's row (a seat the server plays, below at 03) has its own token, the thing it is named for (a teapot for Teapot), and `TableCopy.practice`
    on the name's line in every row, quieter than `NightCopy.you` (the word alone, no outline; `NightCopy.you` stays the one outlined tag), for host and guests;
    it is never dimmed (no phone to drop) and counts in `TableCopy.seated` and `TableCopy.start` (a practice change on its way included).
    A table set for a number with fewer come shows `TableCopy.playWith` beside them like any other:
    that state is 15 words, one over 14, its own allowance (the tag is one word, the same on each practice row), reached only by a host who held
    `DeckCopy.players`.
- **Pass:** guest says "Wait or scan"; host says "Show the code, then deal".

**03 Tonight's game** (host; the set-up page, editable before anyone joins and until the deal)
- **One thing / loudest:** nothing is required; amber `DeckCopy.done`.
- **Locked until:** never locked, and always `DeckCopy.done`:
  with the right number of cards `DeckCopy.done` leaves;
  with the wrong number the first `DeckCopy.done` or Back stays, brings the count line into view and gives it a short shake (reduced motion: a colour flash),
  and the second leaves, so the host is never trapped (the table's code, to let friends in, is on 02, and its button leads back).
  The count line (`DeckCopy.countFix`) says what to do, in the player's words and one face.
  A host who changed only a timer is never stuck, and a deck is always fixable in one tap (a chip, a card in or out, or the number).
  The server stays the authority (the deal refuses a deck that is not players + 3; `deal.need` and `deal.have`):
  the phone only shows the distance. Changes are saved as they are made, so none is discarded.
- **Copy:** `DeckCopy.headline`; `DeckCopy.players` with a stepper
  (within the server's range: never below who is here, never above what the table holds; `DeckCopy.any`, an open table, only with an automatic deck) and, at a
  number, `TableCopy.seated` with every seat drawn;
  the three chips (`DeckCopy.chips`); with a count to meet, the count line (`DeckCopy.count`, or `DeckCopy.countFix` with the fix) over a pip for each card
  needed (the cards over in the danger ink, no gap);
  every role face up in a grid (names exempt), a tap puts one in, a lit card's minus takes one out (spoken `SpokenCopy.takeOut`);
  every length the server has, each its name and a stepper over its value, in this order:
  `DeckCopy.talk`, `DeckCopy.vote`, `DeckCopy.night`, the Doppelganger's (the role's name; the row is there only while the deck holds a Doppelganger),
  `DeckCopy.look`, `DeckCopy.nightMinimum`, `DeckCopy.droppedPhone`, `DeckCopy.hostAway`;
  values `CommonCopy.seconds`, `DeckCopy.minutes`;
  0 is `DeckCopy.noClock` for the talk and the vote (no deadline: it ends when everyone is ready) and `DeckCopy.off` for the rest.
  Under each name but Talk and Vote a caption of two or three words says what the timer is
  (the owner, 23 November 2026: "The timers aren't really explained"; caption face, full ink, set once, no help screen):
  Look `DeckCopy.lookCaption`, Night `DeckCopy.nightCaption`, the Doppelganger's `DeckCopy.doppelgangerCaption`, Night minimum `DeckCopy.nightMinimumCaption`,
  Dropped phone `DeckCopy.droppedPhoneCaption`, Host away `DeckCopy.hostAwayCaption`.
  Button `DeckCopy.done`; with practice players switched on (hidden, below), `TableCopy.practice` with a stepper under Players.
  **37 of 37 words (22 and the six captions' 15);
  the practice state (below) has its own allowance, 38, and the deck-does-not-fit state 43 (the count's line).**
- **Removed:** the pace chips "Quick", "Normal", "Long" and their tiles (the owner: "I just need the things to be editable"), the face-down deck and
  `TableCopy.editDeck` (the deck is always face up), "Use this deck" (now `DeckCopy.done`).
- **States:**
  - The deck stays automatic (a chip) until a card is changed;
    then it is the host's own, from the cards shown, for the number (an open table takes who is here, at least 3), and no chip is selected.
    Tapping a chip returns it to automatic.
  - Every change is saved as it is made; a new table shows the server's own lengths.
    What shows while a change is on its way is the server's state with only that change taken from the phone.
    A change the server refuses (the table moved under it) is dropped and the page read again, never `BannerCopy.notSent`.
  - No length the page offers can freeze a game:
    with `DeckCopy.droppedPhone` at 0, Talk, Vote and Night each need a clock, and with any of them at 0, `DeckCopy.droppedPhone` is at least 1 s
    (the server's rule; the steppers' ranges are the server's).
  - Holding a portrait opens 03b.
  - Dealing without opening 03 stays three taps.
  - **Practice players** (owner, 22 November 2026: "hidden enable so it's not visible to everyone").
    Holding the word `DeckCopy.players` itself (not the room beside it) switches them on for this table;
    once on, a `TableCopy.practice` stepper under Players (its name in the action face) sets how many sit, 0 to the most the server says may, and the row
    answers the hold at once. With none seated, holding `DeckCopy.players` again switches them off and the row goes;
    with some seated a hold does nothing (they are taken away one by one with the minus first), so a thumb resting on the word never removes everyone.
    Nothing on any screen offers or names the gesture, and a tap on `DeckCopy.players` only dims it.
    A practice change shares the settings' lane:
    it shows at once, Deal waits for it, and `BannerCopy.tryAgain` never undoes a newer change.
    What to tell the owner: "On the set-up page, press and hold the word Players."
- **Pass:** "Set it for eight, then wait."

**03b Role sheet**
- **One thing / loudest:** read it; portrait and name.
- **Copy:** the role text plus `RoleSheetCopy.close`.
- **Removed:** "Take out of deck", "Good with", "Acts at night".
- **States:** opens by holding any role card (03, the 02 strip, the 08 strip).
- **Pass:** "Read, then Close."

**04 Your card**
- **One thing / loudest:** hold the card; a face-down card at 60% of the screen height.
- **Locked until:** `CardCopy.ready` unlocks after a 0.8 s reveal; until then the button says `CardCopy.readyLocked` (23 November 2026: a locked button says what unlocks it).
- **Copy:** `CardCopy.headline`; `CommonCopy.hold` (as the cue);
  `CardCopy.readyLocked`, then `CardCopy.ready`, then `CommonCopy.readyDone`;
  pips `CommonCopy.progress` (playtest: a bare "1 of 5" read as cards).
  Held face: the role text.
- **Removed:**
  - The card arriving face up, and "Holding…" (3).
  - "I know my card" being loud (4).
  - Token pips (9).
  - The host's "Don't wait": the 30 s backstop covers it.
- **Clock:** the time left in the look stage, in every state (before Ready, the card held open, after Ready, a restart):
  the clock banner (`ClockBanner`, the server's `deadline`), `CardCopy.headline` its title; it never covers the card or the button.
  Its candle burns down; no line.
  No words of its own. A table that sets no look length has no look stage
  (24 November 2026, owner: "there's no timer in some stages, even though there's one under the hood": a stage the server times is a stage the phone counts down; `frontend/test/helpers/stage_clock.dart`).
- **States:** see the look stage table; a phone still unrevealed when the night opens goes to 06 with the others.
- **Pass:** "Hold the card."

**05 Night, between**
- **One thing / loudest:** wait; the clock banner (`CommonCopy.nightTitle`) over the sleeping village.
- **Copy:** `CommonCopy.nightTitle`.
- **States:** shown only while `/me` loads (section 7); after a Choose the board stays.
- **Pass:** "Wait."

**06 Night board**
- **One thing / loudest:** hold `NightCopy.you`, tap a card, then Choose; the board.
- **Locked until:** Choose needs a whole pick by the server's prompt (section 8); no hold gate.
- **Copy:** the board's title (`CommonCopy.nightTitle` for a sleeper, else the prompt's, see "The board's title" above);
  captions `NightCopy.you`, `NightCopy.left`, `NightCopy.middle`, `NightCopy.right`, and `NightCopy.centerLabel` on the strip
  (the Seer's board: `NightCopy.seerSeats`, `NightCopy.seerOr` and `NightCopy.seerCenter` instead);
  the clock banner. Button: `NightCopy.chooseNone` (disabled), `NightCopy.chooseMore`, then what will happen (`NightCopy.see`, `NightCopy.swap`) or the role's
  pass (`NightCopy.skip`, `NightCopy.keep`, `NightCopy.chooseForMe`: `NightCopy.you` alone picked), then `NightCopy.chosen`.
  `CommonCopy.hold` is on `NightCopy.you` only as on 04: on a device that has never held a face.
  Held face: role name, instruction, window-1 page; for a role told a team, the team leads as the end board's cards, the role small under it (section 3, "Where the team shows").
- **Layout (product owner, 20 November 2026):** the other players' cards in balanced rows;
  the player's own card (`NightCopy.you`) is not among them but in front of them, on a paper place beside the table's three cards, in the same place and size on
  every phone.
- **Own card face down (owner, 28 November 2026):** "I remember saying the own role card should be hidden as well."
  The `NightCopy.you` card lies face down: 04's card back, in the place and size it had, the caption still `NightCopy.you`; nothing on it or spoken for it names
  the role. Held (04's hold) it shows the held face; let go, it hides. It is still the "do nothing" choice for every role that has one
  (a tap anywhere on its paper place picks it; the button says `NightCopy.skip`, `NightCopy.keep` or `NightCopy.chooseForMe`).
  The screen is dressed up (paper, one lantern of light, the village behind the board):
  the title and the seconds on the clock banner.
- **Removed:**
  - The pre-selected Cleo; "Your turn · Seer" and the role portrait; "Look at Cleo's card".
  - "Do nothing tonight": keeping your own card replaces it.
- **States:** see the window tables. Two center cards (11): the button (`NightCopy.see`) shows exactly what will be sent.
- **Pass:** "Hold You, tap a card, Choose."

**07 What you saw**: removed (section 7); its faces are My night's on 08 ("07 faces" above).

**08 Talk**
- **One thing / loudest:** talk; the clock banner, then `TalkCopy.myNight`.
- **The square (owner's choice, 23 November 2026):** the clock banner, `TalkCopy.headline` its title
  (the owner chose A on the board, 28 November 2026: "A. The banner from the other screens (adds "The village wakes")");
  a board holding the deck in play (one pile per role (`TalkCopy.deckCount`), the Werewolf team's red) and every player as a name tag with their sigil;
  `TalkCopy.myNight` sealed at the board's foot;
  `TalkCopy.readyToVote` is the screen's one amber action with the count under its words (`CommonCopy.progress`), `CommonCopy.readyDone` in navy once tapped,
  tapped again to take it back. No marks on the tags and no list of who is ready.
  The night's ground, never the day's. Timer digits `CommonCopy.seconds`, the unit set smaller than the number.
- **Locked until:** `TalkCopy.readyToVote` is never locked.
- **My night** is one picture, not pages: your card on top, what you touched below it (a face-up card is one you saw, a face-down card one you did not), threads
  between them, and one sentence (`NightStoryCopy.copiedCenter`), the same shape on every phone.
- **Opening (owner, 29 November 2026: "Hide it until I hold"):**
  every phone opens the talk with My night SEALED, every role alike; the seal stirs until the first hold (taught once
  by doing it; no words).
- **My night is held, and shows on the board
  (owner, 23 November 2026: "The 'My night' thing seems like it floats: depending on where I tap it, it shows up in a different spot"):**
  press and hold the sealed note, and the player's night shows on the board, from its top, in the same place wherever the note is held,
  ONLY WHILE HELD (it is not a sheet, and no tap opens it); the ack goes the first time it shows.
  A screen reader, a switch or the keyboard activates the note instead:
  it shows until activated again, and is put away by a change of screen, another route over it or the app leaving the foreground.
  Nothing about it vibrates.
- **Night order (#340):** a rail on the board's right edge: a moon, one round face per role in the deck that wakes, in the
  order they wake (a role with several cards once; the Werewolf team's red), a sun, one thread through them. No words.
  At rest nobody is marked; with My night held, the player's own role (as dealt) is lifted and outlined, `NightCopy.you`
  under it. The cards and name tags lay out in the board minus the rail. The portraits and the names outrank the rail: at rest,
  where its width would leave the deck words alone that the whole board draws with portraits, or push a name tag or pile
  the whole board shows under its fade, the board takes its whole width and no rail is drawn; held, it is always drawn, in its place. No role that wakes: no rail. Not a control: a
  screen reader hears `SpokenCopy.nightOrder` (the own role `SpokenCopy.nightOrderYou`). The order is the app's
  (`nightOrder`, `frontend/lib/design_system/models/role.dart`), the server sends none before the end board.
- **Deck:** in columns, sized to the room under My night (two at the acting size, then the caption size, then three; then the names alone):
  every chip whole and on screen at 320 wide, text x1 and x1.3, never under a fade.
  The large My night box only where the deck still fits under it.
- **Removed:** "Left to talk", "Hold to peek", "In the deck tonight". Tokens on the pips.
- **States:**
  - Never paused. No host button. No dropped-player copy.
  - Holding a deck portrait opens 03b.
- **Pass:** "Talk; hold My night."

**09 Vote**
- **One thing / loudest:** pick a name; the rows.
- **Shadow paper:** the square's world:
  the clock banner, `VoteCopy.headline` its title;
  a board with every player as a slip of paper in seat order, `VoteCopy.noOne` last (night-blue, a coiled rope);
  your own name is never listed; the pick lifts with the paper mark;
  on the cobbles the one plaque with the count (`VoteCopy.progress`) under its words.
  The night's ground, never the day's.
- **Locked until:** a pick: the plaque says `VoteCopy.pickName`, locked; a tap on it nudges the names.
- **Copy:** `VoteCopy.headline`; `VoteCopy.pickName`, `VoteCopy.voteFor`, `VoteCopy.changeTo` (`VoteCopy.noOneInLine` as a name); timer digits.
- **Removed:** the pre-selected Cleo. The red X. Tokens on the pips. "Seconds to choose". The host's "Don't wait".
- **A given vote** (the owner, 22 November 2026: "B: red row and seal"): the row turns dried-blood red with a wax seal on its sigil.
- **States:**
  - The picked row lifts and gets an ink outline. Tapping another row moves the pick.
  - Given, the plaque is a check and the count, no button. Every other row stays tappable (issue #339): a tap
    lifts it, sends nothing and asks `VoteCopy.changeTo`, which moves the seal.
  - A practice player's row carries `TableCopy.practice` after the name.
  - The vote's length is the table's `DeckCopy.vote` (03).
- **Pass:** "Tap a name, then Vote for it."

**10: the end board**
- **One thing / loudest:** who was hanged and whether you won, on one notice board; the reveal plays once on a
  phone that was in the game, and one touch settles it.
- **Copy, layout, motion and states:** `docs/specs/frontend/end-board.md` (it wins for this screen).
- **Requests:** Play again, Edit deck (play again, then 03) and Leave are `Pending`, as every request.
- **Pass:** host says `EndCopy.playAgain`; guest says "Wait or Leave".

### Banners and errors (6 words maximum each)

| Situation | Copy |
|---|---|
| `lobby_not_found` | `BannerCopy.lobbyNotFound` |
| `lobby_full` | `BannerCopy.lobbyFull` |
| `lobby_closed` | `BannerCopy.lobbyClosed` |
| `already_in_lobby` | `BannerCopy.alreadyInLobby` + `BannerCopy.goThere` |
| The table was closed | `BannerCopy.tableClosed` + `BannerCopy.goHome` |
| A request failed | No words: the lantern goes out (`LostSign`, read out `BannerCopy.notSent`) beside a `BannerCopy.tryAgain` scrap |
| This phone is offline, any phase | No words: the lantern goes out (read out `BannerCopy.offline`), with `BannerCopy.tryAgain` where a load waits on it |
| A wait that lasts, nothing failed | No words: the lantern keeps swinging |
| Storage was wiped mid-game | `BannerCopy.leftGame` + `BannerCopy.goHome` |

### Deck chips

Simple, Classic and Chaos for each table size: `docs/specs/onuw/recommended-setups.md` (its one table; the server builds
the deck at the deal).

## 4. Server needs

The server's side of this spec is in `docs/specs/onuw/api-contract-v2.md`: the `choose` action (read by the table
"How the server reads a `choose`" above), answers the same for every role (only `wrong_stage`, `already_chosen` and
`bad_request`, none depending on role; a pick invalid for the role is not an error), one `choose` per window (the
Doppelganger two in window 1), one group `night_window` event per window, the automatic deck from the chips
(`deck: "auto"`, `deck_chip`), the server's default lengths, and the `/join/*` link. The phone never decides what a
pick means.

## 5. Build order hooks

The cold-read pack (`just playtest-pack`): the host, guest, sleeper and Seer journeys, and a host setting up a table
for eight.

## 6. Open risks

1. **A screen reader speaks the held face aloud**; only earphones prevent it.
2. **"Vote for {name}" is readable by a neighbour before the vote.** It was kept because naming the person tested well.
3. **The first-valid-action rule can surprise a newcomer** (a Seer who taps a player, then the center). My night tells them the truth afterwards.
4. **A short window 1** is tight for the Doppelganger. Simple decks leave her out.
5. **Faces can still be read from the side up close.**

## 7. Amendment: stages are named; nothing waits (20 November 2026)

These override the text above.

**Every stage-scoped request names its stage.** `/me/` carries an opaque `stage` string that
changes whenever the thing a tap would mean changes (the look stage, window 1, window 2, the
talk, the vote, each tied to the game so an old one can never match). `choose`, `ready`, `vote`
and the host's advance send it back; a request for a stage that has passed is answered
`409 wrong_stage`, the same for every role, and does nothing: a late tap never lands in the next stage.

**No delays, and no assumed lengths.** Every length is the table's own setting (the defaults are the server's);
where this spec says "15 s" or "30 s", read "the table's setting".

- **The phone never waits for the answer to change what others can see.** On Choose the picks
  clear and the button locks at once, on every phone, before the response arrives. Nothing
  about the answer shows on a phone that has nothing in it. The server does the same reads for
  every role and writes only what changed; timing the network is outside
  what this app defends against.
- **A settled result opens by itself, once (owner, 25 November 2026: "The seer thing is
  actually weird. It should show when the person selects").** A role whose result is fixed the
  moment it chooses (the Seer, the Robber, the Troublemaker, the Drunk, a lone Werewolf's
  centre look, the Doppelganger's follow-up as any of them) gets it in the choose's answer.
  It opens right after Choose, on the held `NightCopy.you` face; a touch puts it away, then
  it is on that held face like any other. A reload or a poll never reopens it.
  A team comes when its role wakes; the Insomniac waits for the window's close, on a held
  face. No tell beyond section 8's. If the answer cannot be built, the choose stands and the
  phone reads `/me/` for it.
- **The result is never lost to the dawn** (owner, 4 December 2026: "Delaying information
  is not a good thing"). A window ending while this phone's result is up or coming (1 to 2
  too) keeps the board on its turn, clock at 0, until a touch; the dawn comes as it lifts.
- **One look.** The Doppelganger's first Choose in window 1 is her look whatever it holds. If
  it holds no other player she has not copied, and her second Choose does nothing, like
  everyone else's.

**"What you saw" is not a separate screen.** When the last night window closes every phone
goes straight to 08 Talk at the same moment (see above). "My night" on
08 shows it (held, on the board, see 08):
one picture of the player's own night, the same shape on every phone, no pages.
"Ready to vote" is never locked (section 8). The results ack is
sent the first time "My night" has been opened. Screen 07 and its copy are removed; 05 is shown only while `/me/` loads.

## 8. Fun first (20 November 2026): where secrecy stops

Product owner: do not over-index on secrecy; the game must hang together and be fun, and
nobody waits. This section overrides anything above that costs a player time, taps or a
wasted turn in order to hide something. The test for any rule: would a table of friends
notice the protection, or only the friction?

**Kept (free for players):** secrets (your card, what you may do tonight, what you saw, your
team) show only while held; every player has a card to tap at night; progress is counts, never
names; a request names its stage; one look for the Doppelganger; no sound or vibration at
night.

**Relaxed:**

- **No gate at night.** Holding "You" shows what you may do; the `hold` cue points at it in a first game only.
- **The button follows the SERVER's prompt** (which cards and how many your role may pick): "Choose a card"
  (disabled) / "Choose 1 more" (disabled) / "See Cleo" / "See Left, Right" / the role's pass (section 3, "The board's
  title"). The cards a pick cannot take are dimmed; a turn cannot be wasted by a slip. Doing nothing is picking "You".
  The phone holds no rules: it compares picks with the prompt's shapes.
- **A phone with nothing to choose** (its prompt is `none`) is asked nothing (playtest, 20 November 2026: "Choose a
  card" contradicted "Night: Sleep."). Its board says the village sleeps; a tap lifts a card and lets it settle,
  nothing is picked or sent; there is no button. A window closes once every phone WITH a choice has chosen (no sooner
  than the table's minimum) or at its deadline.
- **One choose per window;** only the Doppelganger, after her look, gets a second pick in window 1 (her board re-arms
  when her result arrives).
- **A held face has no cap;** it hides on release. It is drawn above the thumb and may use the full role card; keep
  faces a similar size, do not police their content.
- **"Ready to vote" is never locked;** the count of who is ready is on the button.
- **The only gates left** are 04 "Ready" (you must have seen your card) and buttons waiting for a valid pick; a tap on
  one replays its cue.
- **The night board's LAYOUT and motion are the same for every role** (same cards, same lift, same button position);
  button text and enabled state follow the player's own picks.

**Pace.** Every length is the table's setting; nothing here adds to it. Each stage ends the
moment everyone present has done their part (looked, chosen, readied, locked); the timers are
backstops. No animation blocks input: the end board's reveal and its night finish on a tap.

**Accepted tells** (the card game has them too): an actor may take a little longer than a
sleeper; a neighbour who reads your button can see how many cards you are picking; the
Doppelganger taps twice; who taps at night (only a phone with a choice sends one, and only
its board has a button), never what they chose; a glance at a board's title (an actor's
says what the role does tonight, a sleeper's "The village sleeps") or at the Seer's three labels. None of these is worth a wait or a wasted turn.
