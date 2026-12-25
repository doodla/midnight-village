# Midnight Village — Design Brief

The app's first design reference; `first-time-play.md` amends it.
Game rules live in `../onuw/`. Where this brief and the rules disagree, the rules win.

The first mocks and the art: `docs/design/README.md`. They are pictures, not the app: what it looks like now is
`just look <state>` and `just screens`.

## 1. What the app is

A phone companion for One Night Ultimate Werewolf played around one table.
Each phone shows that player's secret card, their night action and their vote.
A server runs every rule. The table is where the game happens;
the phone stays out of the way unless it is needed.

- 3 to 10 players, about 10 minutes a game.
- Guests only. No accounts.
- Version 1 is for phones held upright, including a phone's browser. On a wider screen the phone layout is shown centered. Tablet and landscape layouts are later.
  A phone held sideways shows one screen over the whole app, "Turn your phone"; upright again, the player is where they were.

## 2. The look

**Chosen: "Shadow paper" (mock row D).** Cut-paper shadow theatre with menace.
It is the one look. A future look would be a separate design with its own layouts, components and original art, not a recolouring of these screens.

| | Shadow paper (version 1) |
|---|---|
| Ground, night | Indigo `#14172f` |
| Ground, day and vote | Cold dawn grey `#cfcbd6` |
| Paper and light text | Bone `#e9e2d0` |
| Danger, Werewolf, your pick | Dried blood `#8f2a24` (use `#c2413a` for thin lines on dark) |
| The one warm accent | Lantern amber `#e3a13a`: one amber fill per screen, the primary button, with a 2 px ink outline on day grounds. A selection is lift plus an outline (bone on night, ink on day), never amber or a fill. (Amended by `first-time-play.md`.) |
| Quiet text on dark | `#aab0cf` |
| Hairlines on dark | `#2c3160` |
| Headline type | Gloock |
| Body type | Figtree |
| Shapes | Squared corners (3 to 6px). Hard offset shadows, no soft glows. |

Rules for the look:

- Night screens are dark, day screens are light. Anyone can tell the phase from across the table.
- Two colours do most of the work. No pastel player colours.
  A player is a name and a **token**: a small round cut-paper emblem (crow, key, moth, bell, thorn and so on) given at the table, so people are recognisable at
  a glance without colour.
- Timers: one clock banner across the top of every timed screen (owner, 28 November 2026).
- Drifting specks are kept, redrawn as paper scraps and ash. Never more than 60 on screen at once. Test early on a mid-range Android phone in the browser and lower the count there if it stutters.
- **Values come from the skin.** Screens read every colour, face, size and shape from the skin, never a literal, so nothing is hard-coded.
  Spacing and motion are shared layout and motion constants, not part of the skin.

### Role art

All 12 role pictures are generated from one style reference (`docs/design/art/roles/PROVENANCE.md`), then
one illustrator tidies the set so they look like one hand made them.

## 3. Rules every screen follows

1. **A player sees only what their role allows.** The host sees nothing extra.
2. **Every phone looks the same until held.** Secret information (your card, what you saw, your teammates) is behind press-and-hold and hides on release.
3. **Nobody stands out at night.** Every phone has the same board; only a phone with a choice sends a `choose`, and a
   sleeper is never waited for (`first-time-play.md`, section 8). No sound or vibration may play on only the acting
   player's phone.
4. **Use the game's own words.** "Center" cards. Players "die". Masons are added as a pair. Nobody can choose not to vote.
5. **Errors say what happened in plain words.** A themed headline is fine if a plain second line follows.
6. **Lay screens out as a stack**, each part starting where the one above ends. Text is larger on some phones; nothing may rely on a fixed position to avoid overlapping.

## 4. Decisions that shape the screens

- **Voting.** Pick a player, then tap "Lock in". Votes are revealed when everyone has locked in. The timer is only a backstop.
- **"My night" box.** One identical press-and-hold box for every player during the talk.
  It shows your dealt card, what you saw, and who your teammates were.
  A player who had no action sees "You slept." Progress is a count and the names still to go (`first-time-play.md`, copy rule 8).
- **Play again.** The host taps it and everyone still connected returns to the lobby with the same players and the same deck. Anyone else taps "Leave".
- **The Doppelganger is in version 1.** It needs its own versions of screen 6 and of the "My night" pages for each role it can copy, and its result must say what it became.
- **Home screen extras.** Online count and recent games are in version 1. Photo avatars are last.

### Decided in the second mock round (19 November 2026)

- **Pictures over lists.** Wherever a player picks a card or a person, they tap a picture:
  role cards in the deck builder, face-down cards with the owner's token at night, token rows in the vote.
  Names always stay visible.
- **Build the deck** is a grid of the 12 role portraits.
  Tap adds or removes; chosen cards are lit with a count, the rest dimmed.
  **Press and hold a role card** to open a sheet that explains it (portrait, team, what it does, how it wins).
- **Pace** lives on the deck screen: talk, vote, night and Copy (the Doppelganger window) lengths;
  every length is the table's setting (`first-time-play.md`).
  The server already takes these as table settings.
- **Night, your action** shows the other players' face-down cards and the three center cards; the player taps the card to look at or swap.
- **No explanatory copy.** Screens say what to do in a few words. Lines that explain the design to the player are cut.
- **Type scale:** `docs/design/type-audit.md` (the owner's choice of 23 November 2026). Every skin is held to it.

## 5. How the night runs

**Decided: one shared window.** Every length below is the table's setting.

1. **Doppelganger window**, only if that card is in the deck.
   The Doppelganger looks at a player, copies the role, and if that role acts (Seer, Robber, Troublemaker, Drunk) does the action straight away.
   This window always lasts the same time, whatever she does and even if the card is in the center, so its length gives nothing away.
   If she has tapped nobody when it closes, the server makes her look (a seeded pick).
2. **Shared window.** Everyone with a choice chooses at once, from the same board (`first-time-play.md`).
   - When the window closes the server works through the choices in the official order: team views, Seer, Robber, Troublemaker, Drunk.
   - Each player is shown their result (Werewolves, Minion and Masons their team, a lone Werewolf the center card they
     picked, the Seer what they looked at, the Robber the card they took) as soon as nothing earlier in the window can
     change it, so most see it on their choose (`settled_at_choose`, `api-contract-v2.md` section 5).
     A team is shown when the window opens (`first-time-play.md`).
   - A window never closes sooner than the table's minimum after it opens, even if everyone has chosen, and it always runs, even if nobody at the table has a choice.
3. **Dawn.** The Insomniac (and a Doppelganger who copied it) is shown their own card. Every phone goes to the talk (8) at once, so theirs does not stand out.

Who wakes as a Werewolf or Mason is decided by the card a player was **dealt**, plus a Doppelganger who copied that role.
A player who was handed a Werewolf card during the night does not wake as one, and a player whose Werewolf card was taken still does.

The reference games hold it (`backend/tests/onuw/data/reference_games.json`).

The Daybreak expansion is not covered. Some of its roles put something on the table that others must see before choosing, and each of those would need its own window first.

## 6. When a phone drops or locks

- Keep the screen awake during a game.
- Wait the table's grace (`disconnect_grace_seconds`) before treating a player as gone.
- Never pause the talk. It happens at the table, not on the phones.
- At night and during the vote, the game waits for a missing player only up to that grace period.
  The talk's Ready works the same: its own clock is untouched, and once everyone still waited for is ready, it ends. A phone
  that never opened the game counts as missing from the deal; one that was at the table as the cards went round, only
  once a dead line would have shown (40 s later), like a phone that drops in the game.
- The host can carry on without a player who has left.
- If the host's phone drops for a minute, the host role passes to the next player who is connected, and goes back to the original host the moment they rejoin.
  It works in a game and at the table between games.

## 7. Sound

- **No narrator in version 1**, neither a voice nor lines on the screen.
- The design keeps one narrator slot so a single voice can be added later. When it is, it plays from the host's phone only and its lines contain no player names.
- No sound effect or vibration may reveal who acted (rule 3).

## 8. Left out on purpose

- Trivia, quizzes, rumours and mini-games while waiting.
- Tablet and landscape layouts.
- A settings screen for the app. Changed on 24 December 2026: there is still no such screen, but a cog at the bottom left of every
  screen opens a sheet with this phone's own settings (Sound, Vibration, Less movement, and the Android app in an Android browser);
  nothing of the game is on it, and of the table only "Show the code" (`frontend/lib/features/settings/README.md`).
- Remote play as a designed mode. It may work, but nothing is built for it.

## 9. Decided

Decided on 18 November 2026:

- **After a game** the host's "Play again" is the only way to restart. There is no "I'm staying" button.
- The Tanner-and-Minion ruling (`../onuw/voting-and-resolution.md`, "Minion Special Rules"), the Drunk who runs
  out of time (`../onuw/night-phase.md`) and Vercel hosting (`docs/dev/deploy-vercel.md`).
