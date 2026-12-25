# The end board

The rules and the owner's decisions for the last screen. What it looks like: `just end-pictures` (every outcome)
and `just look`; sizes and positions are the code (`frontend/lib/features/game/domain/end_*.dart`,
`frontend/lib/features/game/presentation/end/`); the words are `EndCopy` and `StoryCopy` (`just copy-page`); the
payload is `contract_samples/` (`GET .../results/`, plus `/me/` for who you are and who hosts).

## 0. What this is

A notice board in the village square at dawn, lit by one lantern. A banner says who was hanged and whether you won;
every player's card is pinned on it, the winners bigger and in the light. The owner: small scraps,
with air between the scraps, the center cards and the plaque. Its foot: your own card's line (3a), then "Leave" and
"Play again" on every phone, no "Edit deck" (that is the table's, 02). The host's Play again takes the table back at
once, home over the hill (`TableChanges.playAgain`); a guest's marks them as wanting another game.

## 1. Rules that hold everywhere

- **Four text sizes:** 24 the banner; 16 names, tags, scraps, slips and the plaque; 14 who starts the next
  game; 12 role strips and the stamps (HANGED, Go again, Left the game).
- **Names are 16 Gloock and are never cut.** A card is always as wide as its name needs.
- **Contrast:** at least 4.5:1, measured on what is really behind the letters.
- **One amber control: Play again,** on every phone. A guest's, once tapped, settles to the Go again stamp their card
  wears; tapped again, it is amber again.
- **The host's Play again never waits on marks,** whoever is marked or gone.
- **Touch targets:** at least 48 tall, even where the scrap looks smaller.
- **One light: the lantern.** Every shadow falls away from it. Cards further from it are a little darker. While What
  happened plays, the moon is the light. **The hanged are never darkened nor greyed,** won or lost (24 December 2026:
  the cards people point at were the hardest to see); their size is still a loser's or a winner's.
- **A Werewolf's card is cut round the face of the portrait the game drew** (`WerewolfPortrait.face`, 24 December 2026:
  the snarl showed only its ears).
- **One death mark: the black ribbon.** HANGED is a stamp seen only during the reveal, then it lifts off.
- **The dealt card** shows only when the dealt role differs from the final one, on your own card as on every other.
- **Hidden information:** everything here is public once the game has ended; only the seal ("you"), the banner's
  second line and your card's line (3a) differ by phone.
- **No added waits:** the reveal uses the motion tokens; one tap finishes it; every control works from the first frame.

## 2. What each mark means

- The banner is red when the Werewolf team wins, or the Tanner without the village; bone otherwise, whoever you are
  (never red because this player lost).
- A tie is said as the reason they hang: "A tie hangs Dev." when No one had as many votes as the most voted, "A tie
  hangs Cleo and Dev." whenever the vote hangs two or more. Not with a Hunter's shot. Where the
  tie takes a line more, "You lose." shortens first, then it says "Dev hanged.": a name, and the votes a lower board
  would hide, matter more than the reason; a count comes last (`endBannerOf`, `EndBanner.drawn`).
- A Doppelganger's card shows the role she copied, its strip "Doppelganger".
- Vote tags hang **under the hanged cards only; when nobody is hanged, under every card**. A vote for no one hangs
  under the No one card. Tags whose names are short share a line (`TagPack`), at every table size; a long one has
  its own. Red twine is the Werewolves' alone; the Hunter's pick is bone twine with a slip.
- A guest sees who starts the next game (14, on a paper slip beside Play again) only while the host is at the table,
  and not while What happened says the host started a new game.
- **The mark:** a guest's Play again sets or clears their mark, shown on the tap; on every phone their card wears a
  green stamp, `EndCopy.againTag`. A stamp, not a paper tag: the owner read a tag as a vote. It sits
  under the name, never on the name, the role's strip, the dealt card, the seal or the ribbon. The marker's own card
  glides whole into view.
- **Gone:** a player who leaves keeps their card in colour, a little more crooked, with a plum stamp,
  `EndCopy.leftTag`, in the mark's place.
- **The Hunter's slip** hangs at its twine, near the two cards it joins (`EndMetrics.slipReach`), covering nothing.
- **Busy:** a Leave on its way shows on Leave alone; Play again stays as it was.
- Marks and the gone show on every phone and after the app reopens, and never move a card: the plan is the result's
  alone.
- Not shown: "Won", "Died", team names, the vote count (the picture carries them), the
  server's `reason` text.

## 3. The layout rule, 3 to 10 players

Computed once from the results: night faces, hidden tags and the reveal never move a card.

1. **Order.** Living winners, living losers (each in seat order), then the dead in the order they died; No one last.
   At seven players or more, when someone hanged, the living Werewolves (what the card plays at the end) stand last of
   the living (24 December 2026: who got away is seen beside who hanged). By the table, not the phone: one order for all.
2. **Rows of two;** a single card is centred; a lone living card joins the dead row, a Werewolf put last only beside
   a hanged card (a long name may still give it a row of its own under the votes, rule 3).
3. **A name that does not fit its slot takes a row on its own.**
4. **Sizes are fixed.** Cards are never made smaller to fit; small tables may grow cards up to 1.3x.
5. **Nothing hangs over a card or a name** (the hard rule, `coversNothing`).
6. **Tilt** is seeded from `player_id`, so a card tilts the same on every phone.
7. **Ties.** Every hanged card sits in the dead row(s), each with its own strand of tags.
8. **Nobody hanged.** No dead row and no ribbon; every card carries its tags; the gallows hangs empty.
9. **When it does not fit, the board scrolls.** Rows never shrink; no scroll bar and no hint words. Six or fewer
   close up in steps (`EndFit`; the last stands a row beside the lantern, not under it) to fit a 360 x 780 phone where
   the hard rule lets them (the owner's wish), and air between rows gives way before a vote is cut; the line (3a) makes
   a few of them scroll a little. Where every player's name can stand in view with the hanged's cards and the top of
   their votes, it opens so, on the most votes, the highest of equals: no vote, Werewolf or own card hides a name, and
   the air at the edges gives way before a vote does.
   Where they cannot, it opens showing the hanged, their votes, the living Werewolves and your own card, which gives
   way first; then the votes win, then the hanged cards. No opening hides a name that another shows on as many whole
   votes. **No edge cuts through a name:** a card cut under its name, at the top edge or the foot, says there is more.
   One exception: nobody hanged, and every clean opening hides a name or a whole vote the top shows.
   Votes that do not fit under a whole hanged card are cut by the foot, at least a third of each first tag in view
   (`EndMetrics.tagShows`): a clean edge would look like the end.
   An end that hides a card shows the edge of one (`EndMetrics.cutLeast`), then a strand of votes that runs past an end
   shows a tag cut there (`EndMetrics.tagShows`), but never at the cost of a name, a whole vote or a hanged card.
   A guest's slip costs the board no height: it stands between the buttons, or on a phone low for its text size
   (`EndMetrics.lowPhone`) beside "What happened"; on its own row only where its words fit neither. It keeps the room
   of the longest name at the table, so nothing moves when another player becomes the host.

## 3a. Your own card's line

One line just over the foot, on every phone about its own player (`ownLineOf`, `EndOwnLine`), second to the hanged,
their votes and who won. **Always one line,** at every size and text size, in **light words straight on the stone:** on
this foot a strip of paper is a button.

- **Your card never moved:** `EndCopy.cardStayed` and that card, also when you swapped two others.
- **One swap:** who did it and the other side first, then the arrows, then you: `EndCopy.youNow` as one phrase, and
  your card right after it.
- **Two swaps or more:** folded: the card you began with, the card you ended with, how many. Began and ended alike: the
  same, never "stayed". A tap plays What happened; it is no button to look at, nor called one.
- **"Now" is said of you, never of another player.** You are "you", never your own name.
- **Only from the timeline** (`myCardOf`), never by comparing the first role with the last. No timeline, no line.
- **Names are whole; the words give way:** what goes first is `EndOwnLine`'s order, last of all it folds. "You now"
  never goes.
- **It never moves the board:** its room is there from the first frame. While What happened plays it is away.
- **It hides no hanged card.** Which games lose votes under the edge: `end_own_line_sweep_run.dart`.

## 4. Copy

Two lines at most at 24, never smaller; every phone builds its own second line. With two winning teams, name the
one you are with; with neither, the first in `winning_teams`. A winning Tanner who is not the only winner reads
`EndCopy.youWinShort`, not `EndCopy.youWinAlone`. "Go on" is a button in every story, until its
last step.

## 8. Motion

Section numbers jump from 4 to 8 on purpose: code comments cite section 8.

Tokens are from `docs/design/feel.md` section 2 (`Motion`). No literal durations.

### The reveal, in place

- It plays once, when the results arrive while this phone is in the game (`revealOf`). A phone that opens in the
  results shows the settled board at once.
- The board shows every card face down in the seat it keeps; no back says who won or who hangs. The banner lies
  furled on the roof (`FurledScroll`).
- The held beat is `reveal` (the owner's no-added-waits rule). Each death lifts and turns face up; HANGED slams on
  with a knock. The banner is taken up off the roof and unrolls down, once. It holds, then drops back to its seat;
  the stamp lifts off and the ribbon is pinned on. Each further death gets its own beat.
- As the last death drops, every other card turns, row by row. Then the dealt cards and seals come out,
  the pool comes on and the tags drop in; last, your own card's line (3a).
- From the vote the board stands up in the dusk (`TableChanges.voteEnds`) face down; the reveal starts as it ends. A
  touch in the dusk ends both.
- Results late: the board's own picture with the lantern below it, never an empty board (`TableChanges.boardLands`).
- **Skip:** one touch anywhere settles it, and the control under it still takes the touch.
- **Reduce motion,** or a screen reader: the settled board at once.

### What happened, on the board

- Calm, one thing at a time: **no auto-advance**; a tap (or a swipe) plays one step; the first step is the deal.
  The step's line is in the banner, which keeps the room its tallest line needs, so the board never moves.
- **A mover that moved nothing has its step:** `StoryCopy.passes`, or `StoryCopy.inMiddle`, one step for those whose
  cards lay in the middle. Passing and sending nothing read the same.
- **Every card the step is about is whole on screen before it plays** (`nightViewOf`).
- **A center card a player touches is lifted onto the board for its step** (the owner: a thread to the foot swept a
  long way); never a bare "Left", "Right" or "Middle"; lifting covers no name, card, seal or tag (`nightLayOf`). The
  board scrolls to show it; where the cards lie too close, the rows under the player slide down for the step. It stays
  in the foot, its thread running down, only where the window is too low for both cards (360x640 at large text).
- **The board reaches the foot all night:** it runs longer than by day, so no sky shows between them.
- **Links** are one part, `CardLink`, clear of every other card; a take and a swap solid, a look and a team gapped
  (red for the Werewolves and the Minion, bone for the Masons).
- **Nothing moves when faces change** (card widths count the night), and the settled board comes back as it stood.

### The host plays again while a guest's What happened plays

- **A guest whose last tap there was "Play again" goes to the table (02) with the host,** with no other tap. Taken back,
  "Leave" tapped since, or What happened opened since: the later wish wins, and they stay in it. A take-back the
  server refuses as too late counts as the tap below.
- **Any other guest stays in it.** The board does not move; the banner shows `StoryCopy.newGame` in place of the step's
  line, until the next step or a step back.
- **One tap on "Play again" (or "Go again") then takes them to the table (02),** also when the tap came just before
  the news.
- **The phone goes to the table (02) when the story ends.** No timer, no countdown. The host's own goes at once.
- **A deal that comes first wins:** the phone goes into the new game, never through 02.

## 9. Haptics

- **No vibration when cards turn,** by the owner's word: not on the reveal and not in What happened.
- **The knock belongs to the stamp.** `Haptics.thud` as each HANGED lands, on every phone. **Nobody hanged:**
  `Haptics.light` once, as the banner unrolls.
- **A skipped or reduce-motion reveal** fires one vibration as the board settles, if none had come yet.
- **Never:** What happened and its steps, a scroll, Leave, or a guest's mark. **The host's Play again:** as every main
  button.

## 10. Accessibility

The banner first; then your own card's line as one plain sentence, though it lies under the board (`EndRead`); then
the board row by row, each card one node of 8 words or fewer; then the center cards and the controls. A card also
says when its player wants to play again or has left; a guest's Play again is a toggle. The decoration is out of
semantics. Text scales until a name would no longer fit a slot; past it, rows of one card.
