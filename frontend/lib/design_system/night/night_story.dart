import 'package:flutter/foundation.dart';

import '../copy/copy.dart';
import '../faces/face_content.dart';
import '../faces/night_report.dart';
import '../models/role.dart';
import 'card_movers.dart';

// A night as a picture story (08's My night, held): the cards as this phone's
// own night LEFT them (a Robber holds the card they took), your own first;
// threads between them; one sentence; then who may have moved your card
// since. A face-up card is one its player knows, a face-down card one they
// do not. Nothing here is about a screen: sizes and paper are the view's
// (`night_story_view.dart`).

/// Who held a card of a story, as its tab says it.
enum StoryWho {
  /// This phone's own card, as its own night left it.
  you,

  /// Another player's card.
  player,

  /// A center card (Left, Middle, Right).
  center,
}

/// One card of a story: whose, its tab's words, and its role when its player
/// knows it (null: face down).
@immutable
class StoryCard {
  const StoryCard._(this.who, this.label, this.role, {RoleId? plays})
    : face = plays ?? role;

  final StoryWho who;

  /// The tab's words: "You", a player's name, "Left".
  final String label;

  /// The role shown face up; null for a card not known.
  final RoleId? role;

  /// The portrait: [role]'s, but for the Doppelganger's own card once she has
  /// copied, which shows the role it is now over its strip (as the end
  /// board's card does).
  final RoleId? face;

  bool get faceUp => role != null;

  /// What a screen reader hears of it.
  String get spoken => role == null
      ? NightStoryCopy.cardDown.fill({'who': label})
      : NightStoryCopy.cardUp.fill({'who': label, 'role': role!.displayName});

  @override
  bool operator ==(Object other) =>
      other is StoryCard &&
      other.who == who &&
      other.label == label &&
      other.role == role &&
      other.face == face;

  @override
  int get hashCode => Object.hash(who, label, role, face);

  @override
  String toString() =>
      '$label:${role?.name ?? 'down'}'
      '${face == role ? '' : ' as ${face?.name}'}';
}

/// A card's place in a story: its row (0 is your own's) and its place in it.
typedef StoryRef = ({int row, int col});

/// What a thread says. A [look] is gapped with a head at the card looked at;
/// [see] is gapped with no head (a team saw each other); a [swap] is two
/// solid threads with a head each (the cards traded places).
enum StoryLinkKind { look, see, swap }

@immutable
class StoryLink {
  const StoryLink._(this.kind, this.from, this.to);

  final StoryLinkKind kind;
  final StoryRef from;
  final StoryRef to;

  @override
  bool operator ==(Object other) =>
      other is StoryLink &&
      other.kind == kind &&
      other.from == from &&
      other.to == to;

  @override
  int get hashCode => Object.hash(kind, from, to);

  @override
  String toString() {
    String at(StoryRef r) => '${r.row}.${r.col}';
    return '${kind.name} ${at(from)}>${at(to)}';
  }
}

/// The one sentence: its words in order, each marked when it is a name (set
/// in the names' face). [text] is the whole sentence.
@immutable
class StoryLine {
  StoryLine._(Object line, [Map<String, Object> values = const {}])
    : parts = _parts(line, values);

  final List<({String text, bool name})> parts;

  String get text => parts.map((p) => p.text).join();

  @override
  bool operator ==(Object other) =>
      other is StoryLine && listEquals(other.parts, parts);

  @override
  int get hashCode => Object.hashAll(parts);

  static final _gap = RegExp(r'\{(\w+)\}');

  /// The gaps that hold names; any other gap holds plain words (a role).
  static const _names = {'name', 'names', 'a', 'b', 'copied'};

  static List<({String text, bool name})> _parts(
    Object line,
    Map<String, Object> values,
  ) {
    final raw = line is Template ? line.raw : line as String;
    assert(
      line is! Template || setEquals(values.keys.toSet(), line.gaps.toSet()),
      '"$raw" fills its gaps',
    );
    final out = <({String text, bool name})>[];
    void plain(String s) {
      if (s.isNotEmpty) out.add((text: s, name: false));
    }

    var at = 0;
    for (final m in _gap.allMatches(raw)) {
      plain(raw.substring(at, m.start));
      final key = m[1]!;
      final value = values[key]!;
      if (!_names.contains(key)) {
        plain('$value');
      } else if (value is List<String>) {
        // "Ana", "Ana and Ben", "Ana, Ben and Cleo".
        for (final (i, n) in value.indexed) {
          if (i > 0) {
            plain(i == value.length - 1 ? ' ${NightStoryCopy.and} ' : ', ');
          }
          out.add((text: n, name: true));
        }
      } else {
        out.add((text: '$value', name: true));
      }
      at = m.end;
    }
    plain(raw.substring(at));
    return out;
  }
}

/// A night told as a picture: [rows] of cards, your own first; [links]
/// between them; [line], the one sentence; [movers], who may have moved your
/// card since you last knew it (none: nothing is said).
@immutable
class NightStory {
  const NightStory._({
    required this.rows,
    required this.links,
    required this.line,
    this.movers = const [],
  });

  final List<List<StoryCard>> rows;
  final List<StoryLink> links;
  final StoryLine line;
  final List<RoleId> movers;

  /// This phone's own card.
  static const youRef = (row: 0, col: 0);

  StoryCard cardAt(StoryRef ref) => rows[ref.row][ref.col];

  /// By value: the same night told twice is one story (so a view keeps its
  /// layout for it).
  @override
  bool operator ==(Object other) =>
      other is NightStory &&
      other.line == line &&
      listEquals(other.movers, movers) &&
      listEquals(other.links, links) &&
      other.rows.length == rows.length &&
      [for (var i = 0; i < rows.length; i++) listEquals(other.rows[i], rows[i])]
          .every((same) => same);

  @override
  int get hashCode => Object.hash(
    line,
    Object.hashAll(movers),
    Object.hashAll(links),
    Object.hashAll(rows.map(Object.hashAll)),
  );

  /// What a screen reader hears: the sentence, every card, then who may have
  /// moved yours.
  String get spoken => [
    line.text,
    for (final row in rows)
      for (final card in row) card.spoken,
    if (movers.isNotEmpty)
      NightStoryCopy.movedBy.fill({
        'roles': [
          for (final (i, role) in movers.indexed) ...[
            if (i > 0) i == movers.length - 1 ? ' ${NightCopy.seerOr} ' : ', ',
            role.displayName,
          ],
        ].join(),
      }),
  ].join(' ');

  /// This phone's night, from its own record only (`/me/`'s `night_results`
  /// as [NightReport] reads them): what it did and saw, never what was done
  /// to it. A Doppelganger's copy is beside her card. [deck] is tonight's,
  /// which everybody sees ([cardMovers]).
  factory NightStory.of(
    NightReport report, {
    Map<RoleId, int> deck = const {},
  }) {
    final copy = switch (report.windowOne) {
      final CopiedResult copy => copy,
      _ => null,
    };
    final saw = report.saw ?? SleptResult.none;
    // Her follow-up came at once; else what window 2 told her.
    final told = _Piece.of(
      copy?.followUp ?? saw,
      StoryCard._(StoryWho.you, NightCopy.you, report.dealt, plays: copy?.role),
      copied: copy?.name,
      gave: !gaveUnknown(report.dealt, deck),
    );
    final beside = [
      if (copy != null) StoryCard._(StoryWho.player, copy.name, copy.role),
    ];
    // Two cards lie side by side; more, and your own is over the others.
    final oneRow = beside.isEmpty && told.others.length == 1;
    StoryRef at(int card) => card == _Piece.you
        ? youRef
        : oneRow
        ? (row: 0, col: 1 + card)
        : (row: 1, col: card);
    return NightStory._(
      rows: [
        [told.own, ...beside, if (oneRow) ...told.others],
        if (!oneRow && told.others.isNotEmpty) told.others,
      ],
      links: [
        if (copy != null)
          const StoryLink._(StoryLinkKind.look, youRef, (row: 0, col: 1)),
        for (final (kind, from, to) in told.links)
          StoryLink._(kind, at(from), at(to)),
      ],
      line: copy == null ? told.line : _copiedLine(copy, report.dealt, saw),
      movers: cardMovers(report, deck),
    );
  }

  static String _one(RoleId role) =>
      (role == RoleId.insomniac ? NightStoryCopy.oneVowel : NightStoryCopy.one)
          .fill({'role': role.displayName});

  /// The Doppelganger's sentence: whom she copied, and what that did.
  static StoryLine _copiedLine(
    CopiedResult copy,
    RoleId dealt,
    NightResult saw,
  ) {
    final role = {'role': _one(copy.role)};
    final whom = {'copied': copy.name};
    return switch (copy.followUp) {
      SeerPlayerResult(:final name) => StoryLine._(NightStoryCopy.copiedSaw, {
        ...role,
        'name': name,
      }),
      SeerCenterResult() => StoryLine._(NightStoryCopy.copiedCenter, role),
      RobbedResult(:final name) => StoryLine._(NightStoryCopy.copiedTook, {
        ...role,
        'name': name,
      }),
      SwappedResult(:final a, :final b) => StoryLine._(
        NightStoryCopy.copiedSwapped,
        {...role, 'a': a, 'b': b},
      ),
      DrunkResult(:final center) => StoryLine._(NightStoryCopy.copiedDrunk, {
        ...role,
        'pos': centerName(center).toLowerCase(),
      }),
      MinionResult(:final names) => StoryLine._(switch (names.length) {
        0 => NightStoryCopy.copiedNone,
        1 => NightStoryCopy.copiedMinionOne,
        _ => NightStoryCopy.copiedMinion,
      }, role),
      DidNothingResult() => StoryLine._(NightStoryCopy.copiedNothing, role),
      _ => switch (saw) {
        NewCardResult(role: final now) when now != dealt => StoryLine._(
          NightStoryCopy.copiedNow,
          {...whom, 'role': now.displayName},
        ),
        NewCardResult() => StoryLine._(NightStoryCopy.copiedStill, {
          ...whom,
          ...role,
        }),
        _ => StoryLine._(NightStoryCopy.copied, {...whom, ...role}),
      },
    };
  }
}

/// What one result says: your own card as it left it, the other cards, the
/// threads between them (by place in [others], or [you]), and its sentence.
class _Piece {
  const _Piece(
    this.own,
    this.line, {
    this.others = const [],
    this.links = const [],
  });

  final StoryCard own;
  final List<StoryCard> others;
  final List<(StoryLinkKind, int, int)> links;
  final StoryLine line;

  /// Your own card, in [links].
  static const you = -1;

  static StoryCard _player(String name, [RoleId? role]) =>
      StoryCard._(StoryWho.player, name, role);

  static StoryCard _center(int at, [RoleId? role, RoleId? plays]) =>
      StoryCard._(StoryWho.center, centerName(at), role, plays: plays);

  static StoryCard _yours(RoleId? role) =>
      StoryCard._(StoryWho.you, NightCopy.you, role);

  /// All three center cards, the looked-at ones face up.
  static List<StoryCard> _centers(Map<int, RoleId> seen) => [
    for (var i = 0; i < NightCopy.center.length; i++) _center(i, seen[i]),
  ];

  /// [result] as a piece; [dealt] is your card as dealt (a Doppelganger's,
  /// once she has copied, showing the role it is now), and [copied] the
  /// player she copied: their card is up already, so a team they are in
  /// shows the others. [gave]: a card you gave away is surely your dealt one
  /// ([gaveUnknown]); else it lies face down, and the sentence says your role.
  static _Piece of(
    NightResult result,
    StoryCard dealt, {
    String? copied,
    bool gave = true,
  }) {
    _Piece team(StoryLinkKind kind, List<String> names, RoleId role, Object l) {
      // One card fewer, never every card of that name: two friends may share
      // one.
      final others = [...names]..remove(copied);
      return _Piece(
        dealt,
        StoryLine._(l, {'names': names}),
        others: [for (final n in others) _player(n, role)],
        links: [for (var i = 0; i < others.length; i++) (kind, you, i)],
      );
    }

    // Your dealt card where it lies now: with the player, or in the center.
    StoryCard gone(StoryWho who, String label) => gave
        ? StoryCard._(who, label, dealt.role, plays: dealt.face)
        : StoryCard._(who, label, null);

    return switch (result) {
      SeerPlayerResult(:final name, :final role) => _Piece(
        dealt,
        StoryLine._(NightStoryCopy.seerPlayer, {
          'name': name,
          'role': role.displayName,
        }),
        others: [_player(name, role)],
        links: const [(StoryLinkKind.look, you, 0)],
      ),
      SeerCenterResult(:final cards) => _Piece(
        dealt,
        StoryLine._(NightStoryCopy.seerCenter),
        others: _centers({for (final (i, role) in cards) i: role}),
        links: [for (final (i, _) in cards) (StoryLinkKind.look, you, i)],
      ),
      RobbedResult(:final name, :final role) => _Piece(
        _yours(role),
        gave
            ? StoryLine._(NightStoryCopy.robbed, {
                'name': name,
                'role': role.displayName,
              })
            : StoryLine._(NightStoryCopy.robberTook, {'name': name}),
        others: [gone(StoryWho.player, name)],
        links: const [(StoryLinkKind.swap, you, 0)],
      ),
      NewCardResult(:final role) when role == dealt.role => _Piece(
        dealt,
        StoryLine._(NightStoryCopy.still, {'role': role.displayName}),
      ),
      NewCardResult(:final role) => _Piece(
        _yours(role),
        StoryLine._(NightStoryCopy.now, {'role': role.displayName}),
      ),
      SwappedResult(:final a, :final b) => _Piece(
        dealt,
        StoryLine._(SawCopy.swapped, {'a': a, 'b': b}),
        others: [_player(a), _player(b)],
        links: const [(StoryLinkKind.swap, 0, 1)],
      ),
      DrunkResult(:final center) => _Piece(
        _yours(null),
        StoryLine._(NightStoryCopy.drunk, {
          'pos': centerName(center).toLowerCase(),
        }),
        others: [gone(StoryWho.center, centerName(center))],
        links: const [(StoryLinkKind.swap, you, 0)],
      ),
      WerewolvesResult(:final names) => team(
        StoryLinkKind.see,
        names,
        RoleId.werewolf,
        NightStoryCopy.werewolves,
      ),
      LoneWerewolfResult(:final look) => _Piece(
        dealt,
        StoryLine._(NightStoryCopy.onlyWerewolf),
        others: [
          if (look case (final i, final role)) ..._centers({i: role}),
        ],
        links: [if (look case (final i, _)) (StoryLinkKind.look, you, i)],
      ),
      MinionResult(:final names) when names.isEmpty => _Piece(
        dealt,
        StoryLine._(SawCopy.noWerewolves),
      ),
      MinionResult(:final names) => team(
        StoryLinkKind.look,
        names,
        RoleId.werewolf,
        names.length == 1 ? NightStoryCopy.minionOne : NightStoryCopy.minion,
      ),
      MasonsResult(:final names) when names.isEmpty => _Piece(
        dealt,
        StoryLine._(NightStoryCopy.onlyMason),
      ),
      MasonsResult(:final names) => team(
        StoryLinkKind.see,
        names,
        RoleId.mason,
        NightStoryCopy.masons,
      ),
      DidNothingResult() => _Piece(dealt, StoryLine._(SawCopy.didNothing)),
      SleptResult() => _Piece(dealt, StoryLine._(NightCopy.slept)),
    };
  }
}
