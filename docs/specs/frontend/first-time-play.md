# First-time play: teach once, say little

The rules and rulings behind every screen, and the owner's rulings on them. What a screen looks
like is its picture (`just look <state>`, `just screens`); what it says is the copy library
(`just copy-page`); what the server sends is `contract_samples/`. This page wins over the mocks;
`docs/specs/onuw/` wins over it. Sections 7 and 8 override the text above them.

## 1. Copy rules

1. **How words are counted.** A word is a whitespace-split piece with a letter in it ("Cleo's" is one).
   Exempt: placeholders (`{name}`), the 12 role names and plurals, "Midnight Village", the table code, digits, glyphs.
   A held face counts with the screen under it. A banner has its own budget of 6 words, its button included.
   Screen-reader labels are not counted but stay 8 words or fewer. A role card's sentences have no limit (rule 9).
2. **Say little, and say when you say more.** A screen has no fixed number of words. A change that adds words a
   player reads says why under "Words added" in its pull request (`tool/words_added.py`; `just handover` prints it).
3. **Headlines.** One per screen, at most 5 words.
4. **Buttons.** 1 to 3 words: a verb, naming the person or card when there is one; a night button says what will
   happen with the picks. A button waiting for input names what is missing. A locked main button says what unlocks
   it (04's Ready says "Look first" until the card is seen). "Done" and "Ready to vote" are never locked. After the
   action it shows the state in one word and stays disabled.
5. **Where rules are stated.** Only in the role text (cards and 03b) and on the night face of "You". Every other
   screen states facts ("Nobody got 2 or more votes.").
6. **Gestures are never explained in text.** The one exception is the cue "Hold".
7. **Reading floor.** 14 px for anything read to act (buttons 15, names 16; owner, 23 November 2026: sizes stay tight, and
   the serif names stay); 12 px for captions, tags, badges. Contrast 4.5:1; a line that says something
   true or is read to follow the game is in full ink (playtest, 21 November 2026: the small pale lines were missed). Counts a step
   larger (15, bold). No uppercase letter-spaced micro-labels. `just screens 390 strict` fails a breach.
8. **Who is pending, never what.** Progress is "{d} of {n}", and at the look, the talk and the vote the names say who
   is still to go, the same on every phone (owner, 8 December 2026: wherever readying or voting is a thing, everyone
   must see who is pending; spec #405). One sign everywhere for "still to go": a drop of navy wax with a bone hourglass
   (`WaitingMark`), whole on the paper at the end of the name's tag or row. Its shape says it, never colour alone;
   never red. It never covers a letter, and a name is never cut.
   - **08:** every player's tag (`NameTag`, `TagState`) lies on the board between the deck and My night. Still to go:
     bright, raised, the hourglass at its end. Done: pressed flat and dimmed. Left (`progress.gone`): torn, dark,
     `CommonCopy.left` at its end, smaller than the name. The lines are filled in seat order; to save a line, a
     short name goes up into an earlier gap. Where names need more room the deck's portraits are smaller, then My night is
     a lower note (`SealedNote.low`, whatever the role), then the tags are smaller; only then are the deck's cards
     names alone, and last the deck scrolls. The tags never scroll, fade or shrink under 14 px.
   - **04:** under the button, a tag for each player still to go.
   - **09:** the row of a player still to vote ends in the hourglass, of one who left in `CommonCopy.left`. Your own
     name is on no row, and the plaque asks for your vote. The rows never change places. Where they do not all
     fit, whoever is still to vote is on screen without a scroll:
     once you have voted, their tags stand over the plaque, from when they fit on two lines to the vote's end; one
     who votes goes from there and no other tag moves. More
     than that: the rows and the count only (`vote_last_waited_for_test.dart`).
   - Your own tag says `NightCopy.you` where the others have their sigil, and is no wider for it: the tags lie the
     same whichever seat, role or night is yours (`talk_opens_sealed_run.dart`).
   - The count is always drawn with them (`CommonCopy.progress`, `VoteCopy.progress`): on the button, in
     words. When the server does not say who is pending, the tags are plain and the count says it alone.
   - A tag that turns settles once, in place (`Motion.settle`; at once with reduce motion); nothing else on 08 or 09
     moves, idles or vibrates. Places depend on the names and the room, never on who is done. A tag is not a button. A
     screen reader hears `SpokenCopy.stillToGo` with the name, and `NightCopy.you` with your own.
   - **Ready stays pressed (04, 08):** the same amber paper, sunk and darker, a check before its words, the count
     under them; words and count never move. On 08 a tap takes it back; on 04 the title turns to
     `CardCopy.nightNext` with the check. A given vote (09) is one line, a check and the count. The navy plate only
     ever means "not yet".
   - **Done is what the server has:** the check, the count, the red row, "Chosen", your own hourglass
     gone. Until then the button stays down with its words and takes no second tap; lost, it says
     `BannerCopy.tryAgain` over what it tries ("Vote for Cleo") until it lands. A lost taking back leaves Ready
     down with its check, over `TalkCopy.takeBack`.
   A practice player is done at once. No copy says whom anyone voted for before the end board; the night names no one.
9. **Sentences.** At most 8 words; only a role card's may be longer (operator, 24 December 2026; section 3, "Role
   text"). No "!" (but `NightStoryCopy.changed`, `shoutKept`), "please", "Are you sure" or "you can". The only questions are
   "Who dies today?" and on the role
   cards the three that name the case a player is in (`questionKept`). Plumbing words ("server", "error", "loading") are banned (`banned` in
   `frontend/test/design_system/copy/copy_rules.dart`).
10. **Amber.** One amber fill per screen, always the primary button; art is exempt. On day grounds it gets a 2 px
    ink outline (amber on dawn grey is 1.55:1). A selection is lift plus an outline (bone on night, ink on day).
    Disabled buttons are outlined, no fill.
11. **Which, how many, where** (issue 37: a title that does not say how many cards is ambiguous). Cover the face of "You" and read the
    title with the board's labels: can the player say which cards, how many and from where, in words a card or label
    on the board carries (a name, "You", "Center", "Left", "Middle", "Right", the Seer's three labels, "card",
    "role")? A title fails on a word no card shows ("table", "deck", "pile"), or when the role may pick two kinds of
    card and neither title nor labels name both. The screen carries what it can before a word does (the dimming).
    A pass button is true for its role: "Keep my card" is the Robber's alone; a Drunk who passes is still swapped
    and a Doppelganger still copies, so theirs says "Choose for me"; every other actor's says "Skip".

## 2. The teach-once cues

**Cue versus gate.** A cue is animation plus the word "Hold", taught once per device. A gate is a game rule (the
exit stays locked until the thing is done) and holds in every game on every phone. A tap on a locked gate replays
that screen's cue for 3 s, also on a phone that has learned it (a newcomer on a friend's phone). A cue never adds a wait.

**Holding.** The face shows 120 ms after the press and hides on release, with no cap (section 8), once drawn. A reveal counts
the moment the face shows, with no minimum time (owner, 8 December 2026: once a player has seen it, they may ready
up). A tap shows it too, for its reading time or until the next tap: one gesture for 04's card, "You" on 06 and 08's My night.
Only while "You" can still be picked is a tap on it a pick. A held face (04, "You" on 06, 08's My night) is drawn above the touch point, never
under the thumb, but for a role's card (24 December 2026): 04's turns over where it lies, and on 06 on a short phone it
reaches down under the finger, the same for every role, where its words would else be under 14 px. Every phone has a face at the same moment, so a held
thumb only means "looking".

**The three cues** (`hold` on 04's card, `night_choose` the first board's wave, `vote_lock` the first vote's
nudge): each learned on its first success, then gone. Whether one shows depends on the device's history, never on
the role; `hold` and `night_choose` show on every phone at once, and the vote is public.

**Accessibility.** With accessible navigation each face is a button ("{target}, hidden. Activate to show.");
activating shows it until activated again, reads it aloud and counts as learned. Face text is out of semantics
otherwise. Reduce motion makes the ring, the wave and the timeline static. With large text names are never cut:
they wrap, or the board takes fewer cards to a row; faces cap their own text scale at 1.6.

## 3. Screens

A copy key in backticks (`TalkCopy.readyToVote`) stands for its words; the words live only in
`frontend/lib/design_system/copy/`. `tool/copy_page.py --check-spec` fails on a key that does not exist and on a
quote in this section that repeats a key's words. Words with no key (a pass line) stay in quotes.

### The night, second by second

- Every phone draws the board from the player list in seat order (its own seat `NightCopy.you`), then the table's
  three cards; never from `valid_targets`. Nothing flashes, nothing is refused, no haptic, no sound. Every request
  and answer is the same for every role.
- **Look stage** (04): Ready sends `ready`; when everyone present is ready, or the backstop fires, every phone goes
  to 06 in the same broadcast, a phone still unrevealed too (its role text is on its `NightCopy.you` face).
- **Window 1** runs, at a fixed length, only with the Doppelganger card in the deck, dealt or in the center;
  every phone sees a board in it. Her board re-arms when her look's answer arrives, under the face that opens
  by itself (section 7).
- **Window 2** always runs; it closes when every present phone with a choice has chosen once (never before the
  table's minimum), else when the table's extra night time after the deadline is over (the clock stays at zero). Cards
  tapped by then count unconfirmed; a Drunk who tapped none gets the seeded swap. Then every phone goes to 08.
- **Extra time** (`DeckCopy.nightExtra`, the host's length on 03): at window 2's deadline those who still owe a choice
  get it, and the window closes as soon as the last has chosen. The deadline does not move: the clock stays at 0, taps
  and Choose go on. The title of a phone that owes a choice becomes `NightCopy.momentLeft` with what is missing
  (`NightCopy.momentNone`, `NightCopy.momentTwo` where every pick is two cards, `NightCopy.momentCards` where picks
  differ in size; then `NightCopy.momentMore`; nothing after a whole pick); every other phone stays as it is. The
  phone reads the length from its own `/me/` (`night_extra_seconds`, always sent): at 0
  no line shows and the window closes at the deadline. A server without this length has no row on 03.
- **Drops and missed closes.** A lost socket puts out that phone's lantern; no other phone changes or
  names it; a stage waits the grace period only for a phone that still owes it something. Back in the same
  window: the same screen, picks kept. Back after a close: the current phase (08 sealed; the end board settled).
  A phone fetches 2 s after its local deadline, then every 5 s until the stage changes.

**How the server reads a `choose`** (and, at the close, an unconfirmed `pick`). It takes the first valid action in tap order. `NightCopy.you` is never a valid target.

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

**The board's title** is the prompt's: the role's night line in a few words on a phone with a choice,
`CommonCopy.nightTitle` on a sleeper's. Each passes rule 11. It has room for two lines on every board, the same
height whatever the role, and is set smaller only past two lines (never under 0.8 at 360 wide). At window 2's 0 it
changes for those who still owe a choice (`DeckCopy.nightExtra`, above).

**The Seer's board names her two kinds of pick where they are** (the owner's choice, 22 November 2026):
`NightCopy.seerSeats` over the seats, a rule with `NightCopy.seerOr`, `NightCopy.seerCenter` on the strip. Every
board keeps the room for these words and leaves it empty (`BoardLayout.seatLabelRoom`), so no card sits elsewhere on
any phone. Her two extra labels are an accepted tell (her title already told).

**The board shows what can be picked** (issue 37). **Until the first tap nothing is dimmed, for every role.**
After it, a card that cannot join the pick is dimmed (its name stays in full ink), read from the
prompt's `shapes` only, and a tap on it still switches the pick (`NightCopy.switchesPick`). `NightCopy.you` is never
dimmed. An unknown prompt `kind` is the generic board and an unknown `shape` is left out, each logged: nothing the
server adds later throws in a player's hand.

### Role text (single source for the 04 face, 03b and the role name on faces)

One card for 04, the held `NightCopy.you` and 03b (24 December 2026), the same places on all 12 roles:
1. The name at the left, its team's tag at the right. A long name is set smaller, never cut.
2. The act: the player's own card, large, with `NightCopy.you` on its strip (red paper for the two on the Werewolf
   team only), beside it a picture of what the role does, then `RoleCopy.tonight` (`RoleCopy.atNight` on 03b) and
   its words. A role that sleeps has a moon and `RoleCopy.sleep`, a little larger than a heading.
3. The Hunter's alone: `RoleCopy.vote`, a face-down card with the death ribbon on a thread from the own card.
4. The win: one small card, and `RoleCopy.winsIf` or `RoleCopy.wins`.
5. `RoleCopy.morning`, words only.

On a given phone and text size the card is one height, and its name, headings and words one size, for every role: what the fullest
card needs. Spare room goes to the own card's art, which is never cropped. Words never go under the reading floor: a card too
tall for its room slides with the finger that holds it, and fades at its foot while there is more. 03b is whole at normal text
size, its name the held card's size. The cards in the center are always drawn as three. Its words are whole sentences: rule 9's 8 words
do not hold for them (operator, 24 December 2026), and for nothing else.
**Only roles in the game are named** (operator, 24 December 2026). In a game (04, the held `NightCopy.you`, 03b from the
talk's deck) a card names the Tanner or the Insomniac only when that role is in `roles_in_game`: the whole deck everybody
sees, dealt and center, never who was dealt what. Each line says in itself which part needs which role (`RoleLine`). By the same set:
- a card no other card in it can swap (`RoleText.maySwap`) says `RoleCopy.nobodySwaps`, and never that someone may;
- the Robber and the Drunk speak of ending a Werewolf only with a Werewolf or a Minion in it (else `RoleCopy.robberWinsNoWerewolf`, `RoleCopy.drunkWinsNoWerewolf`).

03b at the table and from the deck page goes by the deck as it is chosen at that moment, with the role held added when it is not in
it. The Werewolf team's name always stays, but in the Robber's and the Drunk's "It may be ...", which
names only what the deck holds.
**Only roles in the game are drawn** too: an example card (the Seer's three, the Robber's, the Insomniac's, the Doppelganger's)
is another role in the deck, the same on every phone, but never a Werewolf, a Minion or a Tanner: on a `RoleCopy.player` card that reads
as a hint. A card back where none is left; the Seer's player is filled before the center. A copied
card never shows the Doppelganger: its holder is the only one. A picture that is the rule itself
(`RoleCopy.winsIf`, the Werewolves' and the Minion's partners) keeps its Werewolf.
The win row shows the act's own example (`examplesFor`). My night's slip and the card after the night go by the same set, and
show no example but what the player saw.
**Tag** (owner, 24 November 2026: a double label was seen): a team's tag never repeats the role's name.

**Where the team shows** (#341): the other Werewolves, the Minion's Werewolves and the other Mason are told when the
role wakes, on the held `NightCopy.you`, and again at dawn in My night; so these role texts say "See", not "At dawn".
On the held face each of them is a card with a name, whole, where the act's picture stands, and the words beside say only what
they are; a long name stands beside its art, on a line of its own. Nobody there: the answer is known, so nothing is asked. It is
the first line under `RoleCopy.tonight` (`NightStoryCopy.onlyWerewolf` or `onlyMason`, a Minion's `SawCopy.noWerewolves`), then only what still applies,
from the role's own words; a lone Werewolf keeps the three center cards. The Insomniac's own small card lies face down at night,
where a face would read as what she saw. The face never covers the board's title or clock.
On a Doppelganger's card her new role is the news: `NightCopy.youAreNow` stands over its name while her night goes on.
**Once the turn is over** the card leaves no order: it says what the turn did, with a picture of every card seen, and how the
card now held wins. A later swap may still move that card, so the small line over the name says what happened, never who the
player is: `SawCopy.youTook`, `SawCopy.cardNow`, and once the night is over `SawCopy.youCopied`. A card given away lies face up only where nobody could
have swapped it before: a Robber's with no Doppelganger in the deck, or a copied Robber's; the Drunk's in the center never does.
A Drunk does not know his card: it lies face
down, and `NightStoryCopy.drunk` stands where a name and a team would. A copied Drunk and a copied Insomniac have a morning of their own
(`RoleCopy.copiedDrunkMorning`, or `RoleCopy.copiedDrunkMorningUnswapped` where nobody can swap it, and
`RoleCopy.copiedInsomniacMorning`): she swaps before the others do, and may see her own card.
**Once the night is over** (`NightReport.you`, `talk: true`; `RoleText.after`) the same card says how you win first, the Hunter's
vote over it, then the portrait with `RoleCopy.lastNight`, in the past, then in the place of the morning My night's own line whether
the card may have moved (`RoleText.since`), with its arrows where it may. A player whose turn told nothing slept, or did nothing. The
Insomniac goes by the card she was dealt: `NightStoryCopy.stayed` or `changed`; one who copied the Insomniac reads `copiedStill` only
while she has the Doppelganger's card, and `changed` for any other, another Insomniac's too.
The Minion is never among her Werewolves.
Whether someone may still swap the card goes by what the player did (`RoleText.maySwapAfter`), on the card and in My night alike.

**Where I chose brevity over precision** (each checked against `roles.md` and `voting-and-resolution.md`):
1. Minion with no Werewolf player: she wins when anyone but a Minion or a Tanner dies, even if she dies too.
   Her card says "a Minion" only with the Doppelganger in the set, who may be the second one (as she may be a second Tanner); else it says "someone else".
2. Hunter "voted for": an unlocked pick counts too.

### 07 faces (and the window pages in 08)

Each line is a fact of the night, in the past: what this phone saw or did then, never what a card is now, since
cards move after a look (playtest, 21 November 2026: a "Werewolf" line about Cleo's card was read at the talk as her
card today). The Insomniac's is the one line still true at the talk: she looks last. One portrait, at most 2 lines.
The faces: `frontend/lib/design_system/faces/face_content.dart`.

### Per-screen sheet

**01 Join**
- One thing: type a name. None of its ways in looks dead: a tap with no name takes the cursor to the name field with
  a short shake; a locked `JoinCopy.join` takes it to whichever field is missing.
- Exactly one amber plaque at any moment (`JoinCopy.join` while a whole code is in the field, else
  `JoinCopy.startTable`); the buttons keep their places when it flips.
- The name is prefilled only from this device's own guest account.
- A table's link on a phone with no sign-in: the web page's own name field stands there before the app
  (`frontend/web/index.html`), and goes once the table, or 01 with the refusal, is drawn under it.
- The scan glyph is not locked by an empty name (a guest told "scan to join" scans first; the name is asked after),
  and is not offered on a table's link (that already names the table).
- The app's download: in an Android browser only, one quiet link `JoinCopy.getApp`, never amber, no banner or dialog.
- The table plays now: no refusal but the wait at its door (`DoorScreen`): their name in 01's picture, `JoinCopy.nextGame`,
  Leave. Seated by itself at the next game; asks only while on screen. No answer: `LostSign`; `BannerCopy.tryAgain` once it asks no more.
- Its last line, small and quiet, always there (every phone passes 01 before its first game, a guest from a link
  too): notes are kept (`NotesCopy.line`). A tap opens a slip with what is in them and what never is.
  On a link's page the keyboard comes up over it.
- Pass: "Type my name."

**01b Scan** (the camera 01's scan opens; Back closes it to 01 as it was)
- Nothing to read while it looks. It reads a table's link (any origin) or a bare code in the server's alphabet;
  anything else is ignored, silently.
- The camera is never touched before the tap and stops the moment the screen leaves.
- A code read joins the same frame, by the same path as typing it (no beat waited out). A refused join returns to
  01 with its banner and the code in its field. Where the camera cannot be used, `ScanCopy.typeCode` opens 01's code
  field: no dead end.
- Pass: "Type the code."

**02 Table**
- Loudest (host): the QR code for `/join/{code}`. An app build with no web address has no QR code.
- `TableCopy.start` (owner, 23 November 2026: plain words) unlocks exactly when the
  server says the deal would go (`deal.ok`). Until then the one main button says what to do and a tap does it:
  players before the deck. The phone holds no deck-size rule.
- **The deck is always face up** (owner, 21 November 2026: everybody sees which characters
  are selected), for host and guests; a deck that does not fit is said once, by the main button.
- Guest: waiting is said by the shape, not a sentence.
- A dropped member's token dims, with no words; a host handover changes that phone's layout, with no words.
- A practice player's row carries `TableCopy.practice`, is never dimmed (no phone to drop) and counts as seated.
- Pass: guest "Wait or scan"; host "Show the code, then deal".

**03 Tonight's game** (host; the set-up page, until the deal)
- Never locked, always `DeckCopy.done`. With the wrong number of cards the first Done shows and shakes the count
  line, the second leaves: the host is never trapped. A deck is always fixable in one tap.
- A card stays where it is when a card is tapped: the count stands over `DeckCopy.done`.
- The server stays the authority on the deck (players + 3); the phone only shows the distance. Every change is saved
  as made; a refused change is dropped and the page read again.
- Every length is the host's to set (owner: every length must be editable; the pace chips are gone).
  Each timer but Talk and Vote has a two- or three-word caption (owner, 23 November 2026: the timers were not
  explained). No length the page offers can freeze a game (the server's ranges).
- The page's last line, small and quiet, tells players that notes are kept on their games (`NotesCopy.line`), as on 01.
- **Practice players** (owner, 22 November 2026: a hidden switch, not visible to everyone): holding the word
  `DeckCopy.players` switches them on; nothing on any screen names the gesture; a hold with some seated does nothing,
  so a resting thumb never removes everyone. What to tell the owner: "On the set-up page, press and hold the word
  Players."
- Pass: "Set it for eight, then wait."

**03b Role sheet**
- Opens by holding any role card (03, the 02 strip, the 08 deck). Pass: "Read, then Close."

**04 Your card**
- Hold the card, or tap it. `CardCopy.ready` unlocks the moment the card has turned over; until then it says
  `CardCopy.readyLocked` (23 November 2026: a locked button says what unlocks it). Under its words stands
  `CommonCopy.progress` (playtest: a bare count read as cards), and under the button the tags of those still to go (rule 8), the button in one place in every state.
  After Ready it stays pressed, and the title says what comes (rule 8). The tags' room is the whole table's from the first frame, so
  the card is one size before Ready and after, and its cream frame hugs it. A tag that is done fades and its row
  closes up; the rows keep their places. The held face comes down to the button, and where the tags leave the card
  low (a small phone, a big table) into the button's and the tags' room as far as reading needs: one height whatever
  the role. While the card is held, the button and every tag are out of sight and take no press, on every phone; let
  go, they are back at once, and nothing on the page has moved.
- The host has no "Don't wait": the backstop covers it.
- Clock: the look stage's time left, in every state (owner, 24 November 2026: some stages showed no timer though
  the server runs one: a stage the server times is a stage the phone counts down). A table with no
  look length has no look stage.
- Pass: "Hold the card."

**05 Night, between**
- Shown only while `/me` loads (section 7): 06 with no cards. Pass: "Wait."

**06 Night board**
- **A secret covers itself again.** A role, a team or anything a player learned shows on a hold or a tap, for as long
  as they look, and is covered after. No card, title or tag keeps saying it. One exception: what a player has just
  learned by their own night action opens by itself and is never cut short. What all may know (who is ready, the
  deck, the names) is not a secret.
- Hold `NightCopy.you`, tap a card, then Choose. Choose needs a whole pick by the server's prompt (section 8).
- Layout (product owner, 20 November 2026): the other players' cards in balanced rows; your own card in front of
  them beside the table's three, in the same place and size on every phone.
- **Own card face down** (owner, 28 November 2026: it was to be hidden too):
  nothing on it or spoken for it names the role; held, it shows the face. It is still the "do nothing" pick.
- Pass: "Hold You, tap a card, Choose."

**07 What you saw**: removed (section 7); its faces are My night's on 08.

**08 Talk**
- The square (owner's choice, 23 November 2026), under the clock banner titled `TalkCopy.headline` (28 November
  2026: the banner of the other screens). The night's ground, never the day's.
- `TalkCopy.readyToVote` is the one amber action, never locked; it stays pressed, a tap takes it back (a double tap is one tap); the count is on it (rule 8).
- **Soundboard:** a horn beside the button opens a strip of pictures over the board's foot, no words; each plays its
  sound on this phone alone. A touch elsewhere closes it and still does what it does. No horn with this phone's sound off.
  Until a phone has opened it, its horn swings once when the talk has opened.
- **Names:** every player's tag (rule 8) lies on the board, between the deck and My night. Where the
  board holds more than the phone leaves (large text on a 360 phone), the band and board scroll together and the
  cobbles stay put.
- **Opening (owner, 29 November 2026: hidden until held):** every phone opens the talk with My night SEALED,
  every role alike; its flap stirs as 08 opens until it was opened once (no words). A hold shows it while it lasts;
  a tap shows it for its reading time, then it covers; the next touch covers it too. Taller than its room it slides:
  with the holding finger, or with one on the open night, which leaves it where it was slid to, its reading time over again.
- **What the night action told (24 December 2026: 31 of 31 such cards stood at 0 s and held up the table):** the card
  the night has open, by itself, by a tap or under a finger, stays over 08 as the day comes, and goes into My night by itself once 08 stands and it was up for
  its reading time (`ReadingTime`), counted from when the day began to come, as its words change then; a touch on it does it at once, a finger on it (since the night, too)
  or a screen reader keeps it. A finger that slides one taller than its room leaves it where it was slid to;
  the next touch puts it away (over 06 too).
  Over 08 it is the card after the night (`NightReport.you`, `talk`):
  how you win now, `RoleCopy.lastNight`, and whether
  the card may have moved since. It leaves the clock and Ready free. News the night's end brings opens as the day begins to come, the sunrise
  behind it. The last one to choose pressed for it, so it goes the same way; what nobody pressed for (the Insomniac's
  look) stays until the first touch anywhere, which still does its own thing. While the card goes, its place takes late taps. Ready answers
  all the while. A phone that slept or was offline as 08 opened plays no card.
- **My night** is one picture, the same shape on every phone. It shows on the board only while held or tapped open, in one place
  (owner, 23 November 2026: it floated, showing in a different spot
  by where the finger fell). Nothing about it vibrates. The board keeps room for its words' slip whole beside the night
  order: where it is taller than the board the cards become chips, then chips of one line, the first
  sentence its short form, the gaps and the held envelope smaller (`StorySqueeze`). At normal text the slip is whole from
  360x640; on a shorter phone only its last lines slide, in the slip, fading into its paper.
  Its slip says how you win now, by the card you know you have, and under a line whether another card in the set may have
  moved it since (`RoleText.since`): `RoleCopy.askAround`, always; or why it cannot have (`nobodySwapped`, `nobodyAfter`,
  `lookedLast`; a Robber reads `nobodyAfter`:
  he could have swapped a card he kept, and a copied Robber may have moved one he took before his turn), left out only where it alone would make the slip slide.
  By the whole deck, never by who holds what.
  Whoever's own phone showed them a new card reads that its night action is not theirs (`RoleText.unplayed`), on the card at
  once and here behind the first sentence: never for a role with no night action, nor the role they played or copied. It is
  the first line left out where the slip would slide; the card always has it.
  A Doppelganger's own card shows the role she copied over her strip, as the end board draws it. Her sentence names
  that role, with "a", never "the": two may hold it. Where the cards are chips her own is not drawn, so the sentence
  says whom she copied, too (`NightStory.inChips`; its short form `brief`).
- **Night order** (#340): a rail of the roles that wake, in order; no words. Only with My night held is your own
  role marked. The order is the app's (`nightOrder`): the server sends none before the end board. Portraits and
  names outrank the rail: with no room over the names' tags it is not drawn at rest. Held, it stands where it stood
  at rest, and the board keeps room for it, its `NightCopy.you` tag whole.
- **Deck:** in columns, sized to the room under My night (two at the acting size, then the caption size, then three;
  then the names alone): every chip whole at 320 wide, never under a fade. Holding a deck portrait opens 03b.
- Never paused; no host button; no dropped-player copy.
- Pass: "Talk; tap or hold My night."

**09 Vote**
- Pick a name. Your own name is never listed; `VoteCopy.noOne` last, a choice like any other: a name's paper and ink,
  a rope on the sigil's dark disc, a little more air over it, no hourglass. The night's ground, never the day's.
- **A given vote**: the seal is pressed on the row at the tap;
  the server has it: the row turns dried-blood red (owner, 22 November 2026, option B).
  A change takes seal and red off the old row at once.
  Every other row stays tappable (#339): a tap asks `VoteCopy.changeTo`, which moves the seal.
  One seal, ever: a lost vote's lifts off and its name stays lifted. Only a lost pick is `BannerCopy.notSent`.
- Who is still to vote is rule 8's. A player who left stays tappable. At rest the
  plaque says the count, or `VoteCopy.voted` where there is none.
- Pass: "Tap a name, then Vote for it."

**10: the end board**
- Who was hanged and whether you won; `docs/specs/frontend/end-board.md` wins for this screen.
- Pass: host says `EndCopy.playAgain`; guest says "Mark Play again, or Leave"; every phone sees who is marked.

### Banners and errors (6 words maximum each)

A refusal is one quiet line of the server's reason (`BannerCopy`). Where nothing the player did was wrong there are
no words: a failed request or a lost phone puts the lantern out (`LostSign`), with `BannerCopy.tryAgain` where a load
waits on it; a wait that lasts keeps the lantern swinging.

### Deck chips

Simple, Classic and Chaos for each table size: `docs/specs/onuw/recommended-setups.md` (the server builds the deck).

## 4. Server needs

The server's side is `docs/specs/onuw/api-contract-v2.md`. The phone never decides what a pick means; a pick
invalid for the role is not an error; refusals never depend on a role.

## 5. Build order hooks

The cold-read pack (`just playtest-pack`): the host, guest, sleeper and Seer journeys, and a host setting up a table
for eight.

## 6. Open risks

1. **A screen reader speaks the held face aloud**; only earphones prevent it.
2. **"Vote for {name}" is readable by a neighbour before the vote.** Kept: naming the person tested well.
3. **The first-valid-action rule can surprise a newcomer** (a Seer who taps a player, then the center). My night tells them the truth afterwards.
4. **A short window 1** is tight for the Doppelganger. Simple decks leave her out.
5. **Faces can still be read from the side up close.**

## 7. Amendment: stages are named; nothing waits (20 November 2026)

**Every stage-scoped request names its stage.** `/me/` carries an opaque `stage` that changes whenever what a tap
would mean changes; a request for a stage that has passed is `409 wrong_stage`, the same for every role, and does
nothing. Where the server then acts for the player (a late Drunk), the board lifts what it took.

**No delays, and no assumed lengths.** Every length is the table's setting (the defaults are the server's).

- **Choose goes down in the tap's own frame, alike on every phone.** The server does the same
  reads for every role; network timing is outside what this app defends against.
- **A settled result opens by itself, once** (owner, 25 November 2026: the Seer's result shows when the pick
  is made). A role whose result is fixed the moment it chooses gets it in the choose's answer;
  it opens right after Choose on the held face, a touch puts it away, and a reload never reopens it. The Insomniac
  waits for the close. The Doppelganger's look opens it too, even when the look timed out; a new turn of the same
  window leaves it open.
- **The Doppelganger's card is one card for every copy:** the art, `NightCopy.youAreNow`, the role as the biggest
  word, what to do now while it is her turn (larger, first under the name), how she wins, her team. A sleeper's
  "Night" row is left out: the board says it. Whom she copied is said here only when the server picked for her; My
  night always says it. It never covers the clock. Once her own turn has moved her card (Robber, Drunk) it says which
  card she took and whose she copied, never what she is now.
- **The result is never lost to the dawn** (owner, 4 December 2026: information is never delayed). A
  window ending while this phone's result is up or coming keeps the board on its turn, clock at 0, until a touch;
  the night's end keeps no board (section 8).
- **One look.** The Doppelganger's first Choose in window 1 is her look whatever it holds.

**"What you saw" is not a separate screen.** The last window's close takes every phone to 08 at once; My night shows
the night there. Screen 07 is removed; 05 shows only while `/me/` loads.

## 8. Fun first (20 November 2026): where secrecy stops

Product owner: do not over-index on secrecy; the game must hang together and be fun, and nobody waits. This
overrides anything above that costs a player time, taps or a wasted turn to hide something. The test: would a table
of friends notice the protection, or only the friction?

**Kept (free for players):** secrets cover themselves again (section 6, 06);
every player has a card to tap at night; progress names who is pending, never what they chose, and the night names
no one; a request names its stage; one look for
the Doppelganger; no sound or vibration at night.

**Relaxed:**

- **No gate at night.** Holding "You" shows what you may do (a role told its team: the board says it); once the turn is over, only what it did.
- **The button follows the SERVER's prompt**; cards a pick cannot take are dimmed, so a slip cannot waste a turn.
  Doing nothing is picking "You". The phone holds no rules: it compares picks with the prompt's shapes.
- **A phone with nothing to choose** has one button, the same whatever the role: `TalkCopy.myNight`
  (December 2026: Werewolves met their partner only in the morning), the name of the envelope that holds the card
  by day; where nobody is, the card says `RoleCopy.sleep`. The card lifts its lower
  edge once, once more if nobody looks, then never. A tap on the card or the button shows it (a press under 0.3 s
  is a tap, though the face showed): one height for every sleeper, covered at a tap or after its reading time, kept by
  a resting finger, open again at will. The foot is empty
  meanwhile, then `NightCopy.nothingToDo`. While the Doppelganger looks (window 1) nobody has been told who is with
  them, so nobody is asked: the title is
  `NightCopy.nightFalls`, the hourglass stands in the button's place (no words, no paper), and a look then does not count. Nothing is sent and nobody waits for it: a window waits only for phones
  WITH a choice.
- **One choose per window;** only the Doppelganger gets a second in window 1.
- **A held face has no cap;** it hides on release. A face is as tall as what is on it; do not police its content.
- **The only gates** are 04's Ready and buttons waiting for a valid pick; a tap on one replays its cue.
- **The night board's LAYOUT and motion are the same for every role**; button text follows the
  prompt and the player's own picks.

**Pace.** Each stage ends the moment everyone present is done; the timers (window 2's plus the extra night time)
are backstops. No animation blocks input.

**Accepted tells** (the card game has them too): an actor may take a little longer than a sleeper; a neighbour who
reads your button sees how many cards you pick; the Doppelganger taps twice; who taps at night (only a phone with a
choice sends one, and only its board has a button), never what they chose; a glance at a board's title or at the
Seer's three labels. None of these is worth a wait or a wasted turn.
