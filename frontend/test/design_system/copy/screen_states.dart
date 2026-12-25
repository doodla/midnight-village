import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/copy/role_text.dart';
import 'package:midnight_village/design_system/copy/win_text.dart';
import 'package:midnight_village/design_system/faces/face_content.dart';
import 'package:midnight_village/design_system/faces/role_steps.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/design_system/night/choose_prompt.dart';

import '../../helpers/sheet/sheet_data.dart';
import 'copy_rules.dart';

// Every state of every screen in docs/specs/frontend/first-time-play.md
// section 3, as the lines visible at once, for the copy rules test. Each
// line is read from lib/design_system/copy/copy.dart. A held face counts
// with the screen under it (copy rule 1). Lines are counted as written, gaps
// unfilled (rule 1 exempts them); the face content
// (lib/design_system/faces/face_content.dart) fills these same templates.

/// A screen's states, by name: the lines visible at once in each.
typedef Screen = ({Map<String, List<Line>> states});

/// Every role text, laid out as the 04 face shows it, or 03b ([sheet]), in a
/// game with the roles [inGame] (null: any).
Iterable<(RoleId, List<Line>)> _roleTexts({
  bool sheet = false,
  Set<RoleId>? inGame,
}) => [
  for (final role in RoleId.values)
    (
      role,
      [
        for (final line in (sheet ? RoleText.sheet : RoleText.of)(
          role,
          inGame: inGame,
        ).lines)
          face(line),
      ],
    ),
];

/// One of every row of the 07 faces table (My night's result pages).
final _saw = <String, List<Object>>{
  'Seer, player': [SawCopy.seerPlayer],
  'Seer, center': [SawCopy.seerCenter],
  'Robber': [SawCopy.robbed],
  'Insomniac': [SawCopy.newCard],
  'Troublemaker': [SawCopy.swapped],
  'Drunk': [SawCopy.drunk],
  'Werewolves': [SawCopy.werewolves],
  'Lone Werewolf': [NightStoryCopy.onlyWerewolf, SawCopy.didNothing],
  'Lone Werewolf, looked': [NightStoryCopy.onlyWerewolf, SawCopy.centerLook],
  'Minion': [SawCopy.werewolves],
  'Minion, none': [SawCopy.noWerewolves],
  'Masons': [SawCopy.masons],
  'Mason alone': [NightStoryCopy.onlyMason],
  'Slept': [NightCopy.slept],
  'Chose, nothing happened': [SawCopy.didNothing],
};

/// The team a role is told when it wakes, in the picture on its card (#341):
/// a card for each of them (gaps: the players' names) and what they are, or
/// the words that stand in their place; under the prompt the server sent that
/// role. What a screen reader hears of it first is in [spoken].
final _team = <String, (RoleId, String, FaceTeam)>{
  for (final (name, role, prompt, team) in const [
    (
      'Werewolves',
      RoleId.werewolf,
      'werewolf_pack',
      FaceTeam.werewolves(['{name}', '{name}']),
    ),
    (
      'one more Werewolf',
      RoleId.werewolf,
      'werewolf_pack',
      FaceTeam.werewolves(['{name}']),
    ),
    (
      'Lone Werewolf',
      RoleId.werewolf,
      'werewolf_lone',
      FaceTeam.werewolves([]),
    ),
    ('Minion', RoleId.minion, 'minion', FaceTeam.minion(['{name}'])),
    ('Minion, none', RoleId.minion, 'minion', FaceTeam.minion([])),
    ('Masons', RoleId.mason, 'mason', FaceTeam.masons(['{name}', '{name}'])),
    ('one more Mason', RoleId.mason, 'mason', FaceTeam.masons(['{name}'])),
    ('Mason alone', RoleId.mason, 'mason', FaceTeam.masons([])),
  ])
    name: (role, prompt, team),
};

List<Object> _stepsShown(RoleSteps steps) => [
  ?steps.over,
  ?steps.unseen,
  for (final piece in steps.act)
    if (piece case CardPiece(label: final word) || WordPiece(:final word)) word,
  steps.winCard.label,
  ...steps.text.lines,
];

NightPrompt _promptOf(String role) =>
    ChoosePrompt.fromMe(recordedMe('me_choose_prompt_$role')).kind;

/// The prompt a copy of [role] brings: the role's own, or nothing to choose.
NightPrompt _followUpOf(RoleId role) => NightPrompt.values.firstWhere(
  (prompt) => prompt.kind == role.name,
  orElse: () => _promptOf('villager'),
);

/// "You" on the board, with the board's title (the prompt's): each prompt's
/// instruction, the card of a role told its team, and the role a Doppelganger
/// became, with what her turn told in the place of tonight's words.
final _you = <String, (NightPrompt, List<Object>)>{
  for (final prompt in NightPrompt.values)
    prompt.name: (prompt, [prompt.instruction]),
  for (final role in RoleId.values)
    'became ${role.displayName}': (
      _followUpOf(role),
      _stepsShown(
        RoleSteps(
          RoleText.copied(role),
          act: RoleSteps.actOf(RoleText.of(role)),
          over: NightCopy.youAreNow,
        ),
      ),
    ),
  'became Drunk, nobody swaps': (
    _followUpOf(RoleId.drunk),
    _stepsShown(
      RoleSteps(
        RoleText.copied(RoleId.drunk, inGame: const {RoleId.drunk}),
        act: RoleSteps.actOf(RoleText.of(RoleId.drunk)),
        over: NightCopy.youAreNow,
      ),
    ),
  ),
  for (final (key, role, lines) in const [
    ('looked for by the server', RoleId.villager, [NightCopy.copied]),
    ('Seer', RoleId.seer, [SawCopy.seerPlayer]),
    ('Seer, center', RoleId.seer, [SawCopy.seerCenter]),
    ('Troublemaker', RoleId.troublemaker, [SawCopy.swapped]),
    ('nothing', RoleId.seer, [SawCopy.didNothing]),
    ('Lone Werewolf, looked', RoleId.werewolf, [SawCopy.centerLook]),
  ])
    'became, then $key': (
      _promptOf('villager'),
      _stepsShown(
        RoleSteps(
          RoleText.copied(role).tonight([for (final l in lines) '$l']),
          act: RoleSteps.actOf(RoleText.of(role)),
          over: NightCopy.youAreNow,
        ),
      ),
    ),
  // The turn over (FaceReport): what happened over the role, or in the place
  // of a role not known; at the talk, whom she copied.
  for (final (key, text, over, lines) in [
    for (final role in RoleId.values) ...[
      (
        'took ${role.name}',
        RoleText.taken(role, by: RoleId.robber),
        '${SawCopy.youTook}',
        [NightCopy.copiedCard],
      ),
      (
        'took ${role.name}, nobody swaps',
        RoleText.taken(role, by: RoleId.robber, inGame: const {}),
        '${SawCopy.youTook}',
        [NightCopy.copiedCard],
      ),
      (
        'found ${role.name}',
        RoleText.taken(role, by: RoleId.insomniac),
        SawCopy.cardNow,
        [NightCopy.copiedCard],
      ),
      (
        'copied ${role.name}, at the talk',
        RoleText.copied(role),
        '${SawCopy.youCopied}',
        [SawCopy.didNothing],
      ),
    ],
    (
      'the Insomniac, still',
      RoleText.copied(RoleId.insomniac),
      NightCopy.youAreNow,
      [NightCopy.copied, NightStoryCopy.still],
    ),
    (
      'a new card',
      RoleText.taken(RoleId.troublemaker, by: RoleId.robber, copy: true),
      SawCopy.cardNow,
      [
        NightCopy.copiedCard,
        NightStoryCopy.became,
        NightStoryCopy.only,
        NightStoryCopy.unplayed,
      ],
    ),
  ])
    'turn over, $key': (
      _promptOf('villager'),
      _stepsShown(
        RoleSteps(
          text.tonight([for (final l in lines) '$l']),
          act: const [],
          over: over,
        ),
      ),
    ),
  // The night over: how you win, last night, whether the card may have moved.
  for (final role in RoleId.values)
    for (final since in [
      RoleCopy.askAround,
      RoleCopy.nobodySwapped,
      RoleCopy.nobodyAfter,
      RoleCopy.lookedLast,
    ])
      'after the night, ${role.name}, $since': (
        _promptOf('villager'),
        _stepsShown(
          RoleSteps(
            RoleText.of(role).after(since),
            act: const [],
            over: '${SawCopy.youCopied}',
          ),
        ),
      ),
  for (final (key, lines) in const [
    ('the Minion', [RoleCopy.minionWasUnseen]),
    ('alone, the Mason', [NightStoryCopy.onlyMason, RoleCopy.otherMasonCenter]),
    ('alone, the Werewolf', [NightStoryCopy.onlyWerewolf, SawCopy.centerLook]),
    ('the Insomniac', [NightStoryCopy.stayed]),
    (
      'the Insomniac, changed',
      [
        NightCopy.copiedCard,
        NightStoryCopy.changed,
        NightStoryCopy.only,
        NightStoryCopy.wasUnplayed,
      ],
    ),
    (
      'the Robber, took',
      [
        NightCopy.copiedCard,
        NightStoryCopy.robbed,
        NightStoryCopy.only,
        NightStoryCopy.wasUnplayed,
      ],
    ),
    (
      'the Insomniac, copied',
      [NightStoryCopy.copiedStill, NightStoryCopy.oneVowel],
    ),
  ])
    'after the night, $key': (
      _promptOf('villager'),
      _stepsShown(
        RoleSteps(
          RoleText.of(
            RoleId.villager,
          ).after(RoleCopy.askAround).tonight([for (final l in lines) '$l']),
          act: const [],
          over: SawCopy.cardNow,
        ),
      ),
    ),
  'turn over, the Drunk': (
    _promptOf('villager'),
    _stepsShown(
      RoleSteps(
        RoleText.copied(RoleId.drunk).tonight(['${NightCopy.copiedCard}']),
        act: const [],
        unseen: '${NightStoryCopy.drunk}',
      ),
    ),
  ),
  for (final MapEntry(key: name, value: (role, prompt, team))
      in _team.entries) ...{
    'team, $name': (
      _promptOf(prompt),
      _stepsShown(team.steps(RoleText.of(role))),
    ),
    'copied, then team, $name': (
      _promptOf(prompt),
      _stepsShown(team.steps(RoleText.copied(role), over: NightCopy.youAreNow)),
    ),
  },
};

/// What a board of [prompt] asks for with nothing picked: its button, and the
/// line at 0 (the app reads it from the prompt's shapes).
(Words, Words) _asked(NightPrompt prompt) => switch (prompt.kind) {
  'troublemaker' => (NightCopy.chooseTwo, NightCopy.momentTwo),
  'seer' => (NightCopy.chooseCards, NightCopy.momentCards),
  _ => (NightCopy.chooseNone, NightCopy.momentNone),
};

/// The buttons a board of [prompt] shows: waiting for a pick, the picks
/// whole (what will happen), passing, and chosen; a sleeper's asks them
/// to look at their card, then is quiet (and carries the plain fallback words no board shows).
List<Object> _buttons(NightPrompt prompt) => [
  if (prompt.instruction == NightCopy.noChoice) ...[
    TalkCopy.myNight,
    NightCopy.nothingToDo,
  ] else ...[
    _asked(prompt).$1,
    NightCopy.chooseMore,
    NightCopy.chosen,
  ],
  prompt.go,
  prompt.pass,
];

/// The sets of roles the words of a card differ by.
final _sets = {
  'every role': RoleId.values.toSet(),
  for (final gone in [
    {RoleId.tanner},
    {RoleId.doppelganger},
    {RoleId.tanner, RoleId.doppelganger},
  ])
    'without ${gone.map((r) => r.name).join(', ')}': RoleId.values
        .toSet()
        .difference(gone),
};

/// How you win now (My night's slip), by the card known and the set.
final _wins = <String, List<Object>>{
  for (final MapEntry(key: name, value: inGame) in _sets.entries)
    for (final (key, wins) in [
      for (final role in RoleId.values)
        (
          role.name,
          WinText.holding(role, inGame: inGame, since: RoleCopy.askAround),
        ),
      ('unseen', WinText.unseen(inGame: inGame, since: RoleCopy.askAround)),
    ])
      'wins, $key, $name': [
        // As written: the heading's gap is the role's name.
        key == RoleId.minion.name ? RoleCopy.minionHeading : wins.heading,
        ...wins.lines.skip(1),
      ],
  for (final since in [
    RoleCopy.nobodySwapped,
    RoleCopy.nobodyAfter,
    RoleCopy.lookedLast,
  ])
    'wins, since, $since': [since],
};

/// The sentences of a new card this phone showed.
final _newCard = <Object>{
  NightStoryCopy.changed,
  NightStoryCopy.robbed,
  NightStoryCopy.copiedTook,
};

/// My night held (08): the picture story's one sentence, each kind (a
/// name list joined with "and"), what a screen reader hears of a card, and
/// the slip.
final _myNight = <String, List<Object>>{
  // The held face's last page: still `HoldToReveal`'s face for the note,
  // which shows the story instead (`away`).
  'dealt': [TalkCopy.dealt],
  ..._wins,
  for (final MapEntry(:key, :value) in _saw.entries) 'face, $key': value,
  for (final line in <Object>[
    NightCopy.slept, SawCopy.didNothing, SawCopy.swapped, //
    SawCopy.noWerewolves,
    NightStoryCopy.seerCenter,
    NightStoryCopy.drunk,
    NightStoryCopy.stayed,
    NightStoryCopy.onlyWerewolf,
    NightStoryCopy.minionOne,
    NightStoryCopy.onlyMason,
    NightStoryCopy.startBecame,
    NightStoryCopy.startCopied,
    NightStoryCopy.startBrief,
    NightStoryCopy.copiedSaw,
    NightStoryCopy.copiedCenter,
    NightStoryCopy.copiedSwapped,
    NightStoryCopy.copiedDrunk,
    NightStoryCopy.copiedMinion,
    NightStoryCopy.copiedMinionOne,
    NightStoryCopy.copiedNone,
    NightStoryCopy.copiedNothing,
  ])
    '$line': [line],
  for (final list in [
    NightStoryCopy.werewolves,
    NightStoryCopy.minion,
    NightStoryCopy.masons,
  ])
    '$list': [list, NightStoryCopy.and],
  for (final (line, one) in [
    (NightStoryCopy.copied, NightStoryCopy.one),
    (NightStoryCopy.copiedStill, NightStoryCopy.oneVowel),
    (NightStoryCopy.changed, NightStoryCopy.only),
    (NightStoryCopy.seerPlayer, NightStoryCopy.only),
    (NightStoryCopy.robbed, NightStoryCopy.only),
    (NightStoryCopy.copiedTook, NightStoryCopy.only),
  ])
    '$line': [
      line,
      one,
      if (_newCard.contains(line)) NightStoryCopy.wasUnplayed,
    ],
  // Two sentences as one line.
  for (final (key, first, then) in <(String, Object, Object)>[
    ('lone Mason', NightStoryCopy.onlyMason, RoleCopy.otherMasonCenter),
    ('copied, then changed', NightCopy.copied, NightStoryCopy.changed),
  ])
    'both, $key': [
      NightStoryCopy.both,
      first,
      then,
      if (then == NightStoryCopy.changed) ...[
        NightStoryCopy.only,
        NightStoryCopy.wasUnplayed,
      ],
    ],
};

List<Line> _face(List<Object> lines) => [for (final l in lines) face(l)];

/// The set-up page's lengths (the Doppelganger's is the role's name).
const _lengths = [
  DeckCopy.look,
  DeckCopy.lookCaption,
  DeckCopy.night,
  DeckCopy.nightCaption,
  // Under Night, from a server that has the length.
  DeckCopy.nightExtra,
  DeckCopy.nightExtraCaption,
  DeckCopy.nightMinimum,
  DeckCopy.nightMinimumCaption,
  DeckCopy.talk,
  DeckCopy.vote,
  DeckCopy.droppedPhone,
  DeckCopy.droppedPhoneCaption,
  DeckCopy.hostAway,
  DeckCopy.hostAwayCaption,
  // The Doppelganger's row (the role's name) and its caption, while the
  // deck holds one.
  DeckCopy.doppelgangerCaption,
  NotesCopy.line,
];

final screens = <String, Screen>{
  '01 Join': (
    states: {
      for (final last in [JoinCopy.lastWon, JoinCopy.lastLost]) ...{
        'empty name ($last)': [
          headline(JoinCopy.title),
          text(JoinCopy.nameHint),
          button(JoinCopy.startTable),
          button(JoinCopy.joinTable),
          text(JoinCopy.online),
          text(last),
          text(NotesCopy.line),
        ],
        // "Join a table" gives way to the code and, until the code is
        // whole, "Join" locked, saying "Code"; "Start a table" the plaque.
        'join a table opened, no code yet ($last)': [
          headline(JoinCopy.title),
          text(JoinCopy.nameHint),
          button(JoinCopy.startTable),
          text(JoinCopy.codeHint),
          button(JoinCopy.codeHint),
          text(JoinCopy.online),
          text(last),
          text(NotesCopy.line),
        ],
        // The code whole: "Join" the plaque, "Start a table" a scrap.
        'join a table opened ($last)': [
          headline(JoinCopy.title),
          text(JoinCopy.nameHint),
          button(JoinCopy.startTable),
          text(JoinCopy.codeHint),
          button(JoinCopy.join),
          text(JoinCopy.online),
          text(last),
          text(NotesCopy.line),
        ],
      },
      'opened from a link': [
        headline(JoinCopy.title),
        text(JoinCopy.nameHint),
        button(JoinCopy.join),
        text(NotesCopy.line),
      ],
      // Came while the table plays.
      'at the door': [headline(JoinCopy.nextGame), button(CommonCopy.leave)],
      'at the door, asking no more': [
        button(BannerCopy.tryAgain),
        button(CommonCopy.leave),
      ],
      // Only a page in an Android browser: a quiet link under the numbers.
      'in an Android browser, Get the app': [
        headline(JoinCopy.title),
        text(JoinCopy.nameHint),
        button(JoinCopy.startTable),
        button(JoinCopy.joinTable),
        text(JoinCopy.online),
        text(JoinCopy.lastWon),
        button(JoinCopy.getApp),
        text(NotesCopy.line),
      ],
      'what is in the notes': [
        headline(NotesCopy.inThem),
        text(NotesCopy.kept),
        text(NotesCopy.never),
        text(NotesCopy.neverKept),
        text(NotesCopy.why),
        button(RoleSheetCopy.close),
      ],
    },
  ),
  // The scanner (spec 01b): no words while it looks; one calm line and a
  // way out when the camera cannot be used.
  '01b Scan': (
    states: {
      'looking': [],
      'camera off': [text(ScanCopy.cameraOff), button(ScanCopy.typeCode)],
    },
  ),
  '02 Table': (
    // The host's: the QR code's "Scan to join", the code's "Code", who is
    // here of how many, "Play with {n}" when fewer came, the set-up (the
    // chip, the talk's length, the roles face up: names exempt), "Edit",
    // the deal button's one label and a quiet labelled "Leave"; Share is a
    // glyph, spoken only.
    states: {
      for (final chip in DeckCopy.chips)
        for (final deal in <Object>[
          TableCopy.start,
          TableCopy.needPlayers,
          TableCopy.needMore,
        ])
          'host, $chip: $deal': [
            headline(TableCopy.scan),
            text(JoinCopy.codeHint),
            text(TableCopy.seated),
            button(TableCopy.playWith),
            button(chip),
            text(DeckCopy.talk),
            text(DeckCopy.minutes),
            button(TableCopy.editDeck),
            button(deal),
            button(CommonCopy.leave),
          ],
      // A table whose deck holds the wrong number of cards: the one button
      // says what to add or remove (and opens 03); "Edit" is hidden.
      for (final fix in <Object>[
        DeckCopy.addCard,
        DeckCopy.addCards,
        DeckCopy.removeCard,
        DeckCopy.removeCards,
      ])
        'host, the deck does not fit: $fix': [
          headline(TableCopy.scan),
          text(JoinCopy.codeHint),
          text(TableCopy.seated),
          button(TableCopy.playWith),
          button(DeckCopy.chips.first),
          text(DeckCopy.talk),
          text(DeckCopy.minutes),
          button(fix),
          button(CommonCopy.leave),
        ],
      // The host's "Leave" asks first, in a sheet over the table.
      'host: leave asked': [button(TableCopy.stay), button(CommonCopy.leave)],
      // Practice players seated (the host switched them on with a hold on
      // 03's "Players"): each row tagged "Practice", for host and guests.
      // Set for a number with fewer come: "Play with {n}" beside them (its
      // own allowance, [stateAllowances]).
      'host, set for a number, practice players, Play with {n}': [
        headline(TableCopy.scan),
        text(JoinCopy.codeHint),
        text(TableCopy.seated),
        button(TableCopy.playWith),
        button(DeckCopy.chips.first),
        text(DeckCopy.talk),
        text(DeckCopy.minutes),
        button(TableCopy.editDeck),
        button(TableCopy.start),
        button(CommonCopy.leave),
        text(TableCopy.practice),
      ],
      'host, practice players seated': [
        headline(TableCopy.scan),
        text(JoinCopy.codeHint),
        button(DeckCopy.chips.first),
        text(DeckCopy.talk),
        text(DeckCopy.minutes),
        button(TableCopy.editDeck),
        button(TableCopy.start),
        button(CommonCopy.leave),
        text(TableCopy.practice),
      ],
      'guest, practice players seated': [
        headline(TableCopy.hostDeals),
        text(TableCopy.scan),
        text(JoinCopy.codeHint),
        text(DeckCopy.chips.first),
        text(DeckCopy.talk),
        text(DeckCopy.minutes),
        button(CommonCopy.leave),
        text(TableCopy.practice),
      ],
      'guest': [
        headline(TableCopy.hostDeals),
        text(TableCopy.scan),
        text(JoinCopy.codeHint),
        text(TableCopy.seated),
        text(DeckCopy.chips.first),
        text(DeckCopy.talk),
        text(DeckCopy.minutes),
        button(CommonCopy.leave),
      ],
    },
  ),
  '03 Deck': (
    // The set-up page: the number of players, the deck face up (role names
    // are exempt), its count, every length with its value. The
    // Practice stepper, only for a host who held "Players", has its own
    // allowance ([stateAllowances]).
    states: {
      for (final open in [true, false])
        open ? 'an open table' : 'set for a number': [
          headline(DeckCopy.headline),
          text(DeckCopy.players),
          if (open) ...[
            text(DeckCopy.any),
            text(DeckCopy.here),
          ] else
            text(TableCopy.seated),
          for (final chip in DeckCopy.chips) button(chip),
          text(DeckCopy.count),
          for (final length in _lengths) text(length),
          text(CommonCopy.seconds),
          text(DeckCopy.minutes),
          text(DeckCopy.noClock),
          text(DeckCopy.off),
          button(DeckCopy.done),
        ],
      // The deck holds the wrong number of cards: the count's line says what
      // to do about it ([DeckCopy.countFix], its own allowance); "Done" stays.
      for (final name in ['too many', 'too few'])
        'the deck does not fit, $name': [
          headline(DeckCopy.headline),
          text(DeckCopy.players),
          text(TableCopy.seated),
          for (final chip in DeckCopy.chips) button(chip),
          text(DeckCopy.countFix),
          for (final length in _lengths) text(length),
          text(CommonCopy.seconds),
          text(DeckCopy.minutes),
          text(DeckCopy.noClock),
          text(DeckCopy.off),
          button(DeckCopy.done),
        ],
      // Practice players switched on (a hold on "Players"; never shown
      // otherwise): their stepper's name under Players, at a number.
      'practice switched on': [
        headline(DeckCopy.headline),
        text(DeckCopy.players),
        text(TableCopy.seated),
        text(DeckCopy.practice),
        for (final chip in DeckCopy.chips) button(chip),
        text(DeckCopy.count),
        for (final length in _lengths) text(length),
        text(CommonCopy.seconds),
        text(DeckCopy.minutes),
        text(DeckCopy.noClock),
        text(DeckCopy.off),
        button(DeckCopy.done),
      ],
    },
  ),
  '03b Role sheet': (
    states: {
      for (final (role, lines) in _roleTexts(sheet: true))
        role.name: [
          headline(role.displayName),
          ...lines,
          button(RoleSheetCopy.close),
        ],
    },
  ),
  '04 Your card': (
    states: {
      // As the spec counts it: the whole role text, with the cue's word.
      for (final (role, lines) in _roleTexts())
        'held, ${role.name}': [
          headline(CardCopy.headline),
          cue(CommonCopy.hold),
          button(CardCopy.ready),
          text(CommonCopy.progress),
          ...lines,
        ],
      for (final MapEntry(:key, value: inGame) in _sets.entries)
        for (final (role, lines) in _roleTexts(inGame: inGame))
          if (role == RoleId.minion)
            'held, ${role.name}, $key': [
              headline(CardCopy.headline),
              cue(CommonCopy.hold),
              button(CardCopy.ready),
              text(CommonCopy.progress),
              ...lines,
            ],
      // The words that go by tonight's set.
      for (final (name, set) in const [
        ('alone in its game', <RoleId>{}),
        ('no Tanner', {RoleId.werewolf, RoleId.troublemaker}),
        ('no Werewolf', {RoleId.tanner}),
      ])
        for (final (role, lines) in _roleTexts(inGame: set))
          'held, ${role.name}, $name': [
            headline(CardCopy.headline),
            cue(CommonCopy.hold),
            button(CardCopy.ready),
            text(CommonCopy.progress),
            ...lines,
          ],
      'face down, before the hold': [
        headline(CardCopy.headline),
        cue(CommonCopy.hold),
        button(CardCopy.readyLocked),
        text(CommonCopy.progress),
      ],
      'ready': [
        headline(CardCopy.nightNext),
        button(CardCopy.ready),
        text(CommonCopy.progress),
      ],
      'ready, the count not known': [
        headline(CardCopy.nightNext),
        button(CardCopy.ready),
      ],
    },
  ),
  '05 Night, between': (
    states: {
      'between': [headline(CommonCopy.nightTitle)],
      'the Doppelganger looks': [headline(NightCopy.nightFalls)],
    },
  ),
  '06 Night board': (
    states: {
      for (final MapEntry(key: key, value: (prompt, face)) in _you.entries)
        for (final label in _buttons(prompt))
          '$label, $key': [
            headline(prompt.title),
            // The clock's number in its last minute.
            text(CommonCopy.seconds),
            text(NightCopy.you),
            // The strip's label (the Seer's board adds her two others), and
            // each card's own.
            for (final label in [
              if (prompt.seats case final seats?) ...[
                seats,
                NightCopy.seerOr,
                ?prompt.strip,
              ] else
                NightCopy.centerLabel,
            ])
              text(label),
            for (final side in NightCopy.center) text(side),
            cue(CommonCopy.hold),
            button(label),
            ..._face(face),
          ],
      // The second turn at 0, a choice still owed: the title's first sentence
      // is the headline, what is missing stands after it. A whole pick has
      // the first alone, over the button as it was.
      for (final prompt in NightPrompt.values)
        if (prompt.instruction != NightCopy.noChoice)
          for (final (missing, label) in [
            (_asked(prompt).$2, _asked(prompt).$1),
            (NightCopy.momentMore, NightCopy.chooseMore),
            (null, prompt.go),
          ])
            'a moment left, ${prompt.name}, $label': [
              headline(NightCopy.momentLeft),
              if (missing != null) text(missing),
              text(CommonCopy.seconds),
              text(NightCopy.you),
              if (prompt.seats case final seats?) ...[
                text(seats),
                text(NightCopy.seerOr),
                if (prompt.strip case final strip?) text(strip),
              ] else
                text(NightCopy.centerLabel),
              for (final side in NightCopy.center) text(side),
              cue(CommonCopy.hold),
              button(label),
            ],
    },
  ),
  '08 Talk': (
    states: {
      // A first game, My night not yet held: the cue's word on it.
      'not held': [
        headline(TalkCopy.headline),
        text(TalkCopy.myNight),
        cue(CommonCopy.hold),
        text(TalkCopy.deckCount),
        text(CommonCopy.progress),
        button(TalkCopy.readyToVote),
      ],
      for (final MapEntry(:key, :value) in _myNight.entries)
        key: [
          headline(TalkCopy.headline),
          text(TalkCopy.myNight),
          text(TalkCopy.deckCount),
          text(CommonCopy.progress),
          button(TalkCopy.readyToVote),
          ..._face(value),
        ],
      // The button of a lost tap, over what it tries.
      for (final tries in [TalkCopy.readyToVote, TalkCopy.takeBack])
        'lost, $tries': [
          headline(TalkCopy.headline),
          text(TalkCopy.myNight),
          text(TalkCopy.deckCount),
          button(BannerCopy.tryAgain),
          text(tries),
        ],
      'a player left': [
        headline(TalkCopy.headline),
        text(TalkCopy.myNight),
        text(TalkCopy.deckCount),
        text(CommonCopy.left),
        text(CommonCopy.progress),
        button(TalkCopy.readyToVote),
      ],
    },
  ),
  '09 Vote': (
    states: {
      // No one is always the last row.
      for (final label in <Object>[
        VoteCopy.pickName,
        VoteCopy.voteFor,
        VoteCopy.changeTo,
      ])
        '$label': [
          headline(VoteCopy.headline),
          button(label),
          text(VoteCopy.progress),
          text(VoteCopy.noOne),
        ],
      // "No one" stands in the button's name, as a player's name does.
      'no one picked': [
        headline(VoteCopy.headline),
        button(VoteCopy.voteFor),
        text(VoteCopy.progress),
        text(VoteCopy.noOne),
      ],
      // Given: the plaque rests as a check and the count, no button.
      'given': [
        headline(VoteCopy.headline),
        text(VoteCopy.progress),
        text(VoteCopy.noOne),
      ],
      'given, no count from the server': [
        headline(VoteCopy.headline),
        text(VoteCopy.voted),
        text(VoteCopy.noOne),
      ],
      'a player left': [
        headline(VoteCopy.headline),
        button(VoteCopy.voteFor),
        text(VoteCopy.progress),
        text(CommonCopy.left),
        text(VoteCopy.noOne),
      ],
      // Practice players among the rows, each tagged.
      'practice players at the table': [
        headline(VoteCopy.headline),
        button(VoteCopy.voteFor),
        text(VoteCopy.progress),
        text(TableCopy.practice),
        text(VoteCopy.noOne),
      ],
    },
  ),
  // The end board: the banner's two sentences (the whole line one and line
  // two of each outcome), the line about your own card, the foot, the slip of
  // the Hunter's pick and the cards' word tags. The names on cards, tags and
  // strips are the players' and the roles', not words.
  '12 End board': (
    states: {
      for (final you in _endYouLines) ...{
        'host, $you': [
          text(EndCopy.hangedToo),
          headline(you),
          text(EndCopy.cardStayed),
          text(EndCopy.picked),
          text(EndCopy.againTag),
          text(EndCopy.leftTag),
          button(EndCopy.whatHappened),
          button(EndCopy.leave),
          button(EndCopy.playAgain),
        ],
        'guest, $you': [
          text(EndCopy.hangedToo),
          headline(you),
          text(EndCopy.cardStayed),
          text(EndCopy.picked),
          text(EndCopy.againTag),
          text(EndCopy.leftTag),
          button(EndCopy.whatHappened),
          text(EndCopy.hostDealsNext),
          button(EndCopy.leave),
          button(EndCopy.playAgain),
        ],
      },
      // The night moved your card: once (names and faces, with one word: the
      // middle's, or another player's), or folded with how many swaps there
      // were.
      for (final word in [EndCopy.middleCard, EndCopy.swapped])
        'your card moved once, $word': [
          text(EndCopy.hanged),
          headline(EndCopy.youWinVillage),
          text(word),
          text(EndCopy.youNow),
          button(EndCopy.whatHappened),
          button(EndCopy.leave),
          button(EndCopy.playAgain),
        ],
      for (final count in [EndCopy.oneSwap, EndCopy.swapCount])
        'your card moved, folded, $count': [
          text(EndCopy.hanged),
          headline(EndCopy.youWinVillage),
          text(NightCopy.you),
          text(EndCopy.now),
          text(count),
          button(EndCopy.whatHappened),
          button(EndCopy.leave),
          button(EndCopy.playAgain),
        ],
      // The reveal at the stamp: the word on the hanged card, the banner
      // just out, the foot live.
      'reveal, the stamp': [
        text(EndCopy.hanged),
        headline(EndCopy.youWinVillage),
        text(EndCopy.hangedStamp),
        button(EndCopy.whatHappened),
        button(EndCopy.leave),
        button(EndCopy.playAgain),
      ],
      'hanged by a tie with no one': [
        text(EndCopy.tieHangs),
        headline(EndCopy.youLoseWerewolves),
        button(EndCopy.whatHappened),
        button(EndCopy.leave),
        button(EndCopy.playAgain),
      ],
      'nobody hanged, count form': [
        text(EndCopy.nobodyHanged),
        text(EndCopy.hangedCount),
        text(EndCopy.youWinShort),
        headline(EndCopy.youLoseShort),
        button(EndCopy.whatHappened),
        button(EndCopy.leave),
        button(EndCopy.playAgain),
      ],
      // What happened: the step's line in the banner, the cue the first
      // time, the scrap that leads back.
      'what happened, the deal': [
        headline(StoryCopy.dealt),
        text(StoryCopy.goOn),
        button(EndCopy.backToResult),
        button(EndCopy.leave),
        button(EndCopy.playAgain),
      ],
      for (final line in _storyLines)
        'what happened, $line': [
          headline(line),
          text(StoryCopy.who),
          text(StoryCopy.loneWerewolf),
          button(EndCopy.backToResult),
          button(EndCopy.leave),
          button(EndCopy.playAgain),
        ],
      // The host played again while this guest is in What happened: the
      // banner says so, and the foot no longer says who starts the next game.
      'what happened, a new game': [
        headline(StoryCopy.newGame),
        button(EndCopy.backToResult),
        button(EndCopy.leave),
        button(EndCopy.playAgain),
      ],
      'what happened, two lines': [button(EndCopy.backToResultTwoLines)],
      'one hanged, two hanged': [
        text(EndCopy.hanged),
        text(EndCopy.andThen),
        headline(EndCopy.youWinShort),
        button(EndCopy.whatHappenedTwoLines),
      ],
    },
  ),
  'Held sideways': (
    states: {
      'over any screen': [headline(CommonCopy.upright)],
    },
  ),
};

const _storyLines = [
  StoryCopy.werewolves,
  StoryCopy.masons,
  StoryCopy.alone,
  StoryCopy.peeksMiddle,
  StoryCopy.minion,
  StoryCopy.minionNone,
  StoryCopy.seesPlayer,
  StoryCopy.seesMiddle,
  StoryCopy.takes,
  StoryCopy.swaps,
  StoryCopy.swapsMiddle,
  StoryCopy.still,
  StoryCopy.now,
  StoryCopy.copiesA,
  StoryCopy.copiesAn,
  StoryCopy.passes,
  StoryCopy.inMiddle,
];

const _endYouLines = [
  EndCopy.youWinVillage,
  EndCopy.youWinWerewolves,
  EndCopy.youWinAlone,
  EndCopy.youLoseVillage,
  EndCopy.youLoseWerewolves,
  EndCopy.youLoseTanner,
  EndCopy.nobodyWins,
];

/// Every banner, with its button.
final banners = <(String, String?)>[
  (BannerCopy.lobbyNotFound, null),
  (BannerCopy.lobbyFull, null),
  (BannerCopy.lobbyClosed, null),
  (BannerCopy.alreadyInLobby, BannerCopy.goThere),
  (BannerCopy.tableClosed, BannerCopy.goHome),
  (BannerCopy.notSent, BannerCopy.tryAgain),
  (BannerCopy.cannotLeave, null),
  (BannerCopy.offline, null),
  (BannerCopy.leftGame, BannerCopy.goHome),
  (BannerCopy.copied, null),
  (BannerCopy.deckDoesNotFit, null),
  (BannerCopy.cannotDeal, null),
];

/// Everything a screen reader says that no screen shows.
final spoken = [
  // Words on a card that no state above lists: the caption of the card a
  // step gave you (My night, held), and the Werewolf team's tag.
  NightStoryCopy.nowCard,
  RoleCopy.werewolfTeam,
  // The end board's cards and middle, said by the screen reader.
  EndCopy.cardYou,
  EndCopy.cardPicked,
  EndCopy.wasRole,
  EndCopy.spokenStayed,
  EndCopy.spokenSwap,
  EndCopy.youSwapped,
  EndCopy.youSwappedMiddle,
  EndCopy.swappedWithYou,
  EndCopy.swappedYouAnd,
  EndCopy.spokenSwaps,
  EndCopy.hangedWord,
  EndCopy.diedWord,
  EndCopy.wonWord,
  EndCopy.againWord,
  EndCopy.leftWord,
  EndCopy.votes,
  EndCopy.middle,
  // A player the table still waits on (04, 08, 09).
  SpokenCopy.stillToGo,
  // 09's given row, and its button's name when it is no one.
  SpokenCopy.yourVote,
  // A lost Ready, vote or Choose (04, 06, 08, 09): what "Try again" tries.
  SpokenCopy.tryAgain,
  // Ready, pressed down (04, 08).
  SpokenCopy.isPressed,
  SpokenCopy.pressedWith,
  VoteCopy.noOneInLine,
  SpokenCopy.hidden,
  NightStoryCopy.cardUp,
  NightStoryCopy.cardDown,
  SpokenCopy.working,
  SpokenCopy.pickFirst,
  // A dimmed night card: a tap still switches the pick.
  NightCopy.switchesPick,
  // 01's scan glyph, and the viewfinder's: what it does, Back and the light.
  ScanCopy.scan,
  ScanCopy.looking,
  ScanCopy.back,
  ScanCopy.light,
  // 02's Share glyph.
  TableCopy.share,
  // 02's sound switch.
  SpokenCopy.sound,
  // 08's soundboard: the horn, and each picture.
  SpokenCopy.sounds,
  SpokenCopy.gasp,
  SpokenCopy.boo,
  SpokenCopy.crickets,
  SpokenCopy.drum,
  SpokenCopy.cat,
  SpokenCopy.clock,
  SpokenCopy.door,
  SpokenCopy.howl,
  // 03's steppers and the grid card's minus.
  SpokenCopy.lower,
  SpokenCopy.higher,
  SpokenCopy.takeOut,
  // 08's night order, said as one line.
  SpokenCopy.nightOrder,
  SpokenCopy.nightOrderYou,
  // A team drawn as cards on a held face, as one line.
  SpokenCopy.team,
];
