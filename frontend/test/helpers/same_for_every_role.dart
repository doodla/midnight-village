// Guard file: a change here needs its line in the pull request (tool/guard_edits.py).
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/faces/face_content.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/design_system/night/night_board.dart';
import 'package:midnight_village/design_system/night/own_night_card.dart';
import 'package:midnight_village/design_system/primitives/art_picture.dart';
import 'package:midnight_village/design_system/primitives/face_down_card.dart';
import 'package:midnight_village/design_system/primitives/hold_to_reveal.dart';
import 'package:midnight_village/design_system/primitives/night_rail.dart';
import 'package:midnight_village/design_system/primitives/until_touched.dart';
import 'package:midnight_village/design_system/skin/skin.dart';
import 'package:midnight_village/design_system/skin/werewolf_portrait.dart';

import 'contract/contract_samples.dart';
import 'finger.dart';
import 'lib_scan.dart';
import 'still_screen.dart';

part 'same_for_every_role_compare.dart';
part 'same_for_every_role_frames.dart';

// What a phone draws, says and does before a hold is the same for every role
// (CLAUDE.md, hidden information): the frontend twin of the server's
// two-deals test. [sameForEveryRole] records a state under each recorded
// role's `/me/` and fails on any difference from another seat at its table.
// [ownCardProblems] holds the night board's own card to its face down rule
// (owner, 28 November 2026: "I remember saying the own role card should be
// hidden as well").

/// The recorded `/me/` samples whose name starts with [prefix]
/// (`me_discussion_`: one per role and night the server records), by name.
List<String> recordedRoles(String prefix) => [
  for (final s in ContractSamples.index)
    if (s.isHttp && s.status == 200 && s.name.startsWith('http/game/$prefix'))
      s.name.substring('http/game/'.length),
];

/// What changes with the seat, not the role (the player's own sigil, their
/// own name tag): [read] says what it is on this frame, from the state's
/// data, never from what is drawn. Those words are written as the
/// Volatile's name wherever they appear, on either phone. A part [drawnFor]
/// says draws them (its words, or null) is recorded in place by kind alone,
/// and its insides are compared as a set: a seat's part moves with the seat.
/// Its pixels are compared but for what draws the Volatile: the parts inside
/// it [shownBy] names, else each text or picture holding its words, a
/// part [shownBy] names with the shadow it casts past its box ([cast]). Its
/// words may never name a role.
class Volatile {
  const Volatile(
    this.why, {
    required this.read,
    this.drawnFor,
    this.shownBy,
    this.cast,
  });

  final String why;
  final String? Function() read;
  final String? Function(Widget widget)? drawnFor;
  final bool Function(Widget widget)? shownBy;

  /// How far past its box the part [shownBy] names paints, at [element].
  final EdgeInsets Function(Element element)? cast;
}

/// The part a comparison is narrowed to, and why the rest of the screen is
/// not compared. The tree is that part's; the pixels are the whole screen's,
/// from the frame [leaving] (what goes, different by design) is gone.
class Narrowed {
  const Narrowed(this.part, this.why, {required this.leaving});

  final Type part;
  final String why;
  final Type leaving;
}

/// Builds [role]'s state; what it returns puts the state away again.
typedef PumpRole =
    Future<Future<void> Function()> Function(WidgetTester tester, String role);

/// What a state must draw alike for every role, and what may differ.
class SameForEveryRole {
  const SameForEveryRole({
    required this.what,
    required this.slept,
    required this.fix,
    this.under,
    this.volatile = const {},
    this.noHold = const {},
  });

  /// The state, as the failure names it ("08 before a hold").
  final String what;

  /// Whether [role]'s night told it nothing: at each table the first such
  /// role is the one every other role there is compared with (else the
  /// table's first).
  final bool Function(String role) slept;

  /// What the failure tells the author to do.
  final String fix;

  /// The whole screen is compared unless this narrows it.
  final Narrowed? under;
  final Map<String, Volatile> volatile;

  /// Tappable parts the gestures do not hold, by the kind they stand in,
  /// each with why.
  final Map<Type, String> noHold;

  SameForEveryRole narrowed(Narrowed to) => SameForEveryRole(
    what: what,
    slept: slept,
    fix: fix,
    under: to,
    volatile: volatile,
    noHold: noHold,
  );

  /// Each Volatile, narrowing or kept hold without a reason.
  List<String> get _unexplained => [
    for (final MapEntry(:key, :value) in volatile.entries)
      if (value.why.trim().isEmpty) 'the Volatile "$key" has no reason',
    if (under case final n? when n.why.trim().isEmpty)
      'the narrowing to ${n.part} has no reason',
    for (final MapEntry(:key, :value) in noHold.entries)
      if (value.trim().isEmpty) 'the kept hold on $key has no reason',
  ];
}

/// The baselines' runs, by comparison, pump, case, role and gesture.
final _baselines = <String, _Run>{};

/// The game a recorded `/me/` is from (null: a sample of no game).
String? _tableOf(String role) {
  try {
    return ContractSamples.map('http/game/$role')['game_id'] as String?;
  } on ArgumentError {
    return null;
  }
}

Map<String?, List<String>> _byTable(List<String> roles) {
  final tables = <String?, List<String>>{};
  for (final r in roles) {
    (tables[_tableOf(r)] ??= []).add(r);
  }
  return tables;
}

/// For each of [roles], a test that builds the state of its table's
/// baseline ([SameForEveryRole.slept]) and then its own ([pump]), records
/// every frame until the screen is at rest (the rest rule,
/// `still_screen.dart`) and a [restWindow] after, and fails on any
/// difference. Then it does a short tap on one tappable part of each kind
/// (every part, for the first pair whose baseline slept), and a hold where the hold is
/// not the tap, each on the state built afresh, and compares again. A role
/// alone at its table fails: its whole screen would go uncompared.
/// [everyFrame] runs at each step; [label] names the case in the test's name.
void sameForEveryRole(
  SameForEveryRole same, {
  required Iterable<String> roles,
  required PumpRole pump,
  String label = '',
  void Function(Duration at)? everyFrame,
}) {
  final tables = _byTable(roles.toList());
  if (tables.values.every((at) => at.length < 2)) {
    test('${same.what}$label: compares something', () {
      fail(
        '${same.what}$label: no two roles recorded at one table to compare: '
        'give it the recorded roles',
      );
    });
  }
  var first = true;
  for (final MapEntry(key: table, value: at) in tables.entries) {
    if (at.length < 2) {
      test('${same.what}$label: ${at.single} has a partner', () {
        fail(
          '${same.what}$label: ${at.single} has no other recorded /me/ at its '
          'table (game $table): its board and clock would go uncompared. Fix: '
          'record another seat at that game (the sample recorder), then '
          '`just samples`',
        );
      });
      continue;
    }
    final base = at.firstWhere(same.slept, orElse: () => at.first);
    for (final role in at.where((r) => r != base)) {
      // One pair, a role that woke against one that slept, taps every part.
      final everyPart = first && same.slept(base);
      if (everyPart) first = false;
      testWidgets('${same.what}$label: $role draws as $base, '
          'every frame', (tester) async {
        if (same._unexplained case final why when why.isNotEmpty) {
          fail('${same.what}: ${why.join('; ')}: say why or take it off');
        }
        final semantics = tester.ensureSemantics();
        final recorder = _Recorder(tester, same)..listen();
        try {
          // A baseline's runs are the same in every test that compares with
          // it: recorded once.
          final openings = <String, _Run>{};
          Future<_Run> of(String r, [_Gesture? gesture]) async {
            final key = r == base
                ? '${identityHashCode(same)}|${identityHashCode(pump)}'
                      '$label|$r|${gesture?.said}'
                : null;
            if (_baselines[key] case final known?) return known;
            final run = await recorder.run(
              r,
              pump,
              everyFrame: everyFrame,
              gesture: gesture,
              settled: openings[r]?.settled,
            );
            if (key != null) _baselines[key] = run;
            return run;
          }

          final opening = openings[base] = await of(base);
          final mine = openings[role] = await of(role);
          same._expectSame(mine, opening, role, base);
          final targets = opening.targets;
          same._expectHoldsKept(targets);
          final kinds = <String>{};
          for (final (i, t) in targets.indexed) {
            if (!kinds.add(t.kind) && !everyPart) continue;
            for (final hold in [false, if (t.holds) true]) {
              final g = _Gesture(i, t.name, hold: hold);
              final b = await of(base, g);
              same._expectSame(await of(role, g), b, role, base, after: g.said);
            }
          }
        } finally {
          recorder.stop();
          semantics.dispose();
        }
      });
    }
  }
}

const _file = 'lib/design_system/night/own_night_card.dart';

/// Where the own card is declared, as `file:line` (the tests run in frontend/).
String _part() {
  final lines = File(_file).readAsLinesSync();
  final at = lines.indexWhere((l) => l.startsWith('class OwnNightCard '));
  return 'frontend/$_file:${at + 1}: OwnNightCard';
}

/// The board's own card, or nothing (a state without one).
Finder get ownCard => find.byKey(OwnNightCard.boardKey);

Set<String> _rolePaths(Element at) => {
  for (final role in RoleId.values)
    for (final wolf in WerewolfPortrait.values)
      at.skin.art.role(role, wolf: wolf).path,
};

final _names = {
  for (final role in RoleId.values)
    role: RegExp(
      '\\b(${RegExp.escape(role.displayName)}|${RegExp.escape(role.pluralName)})\\b',
    ),
};

String? _named(String words) {
  for (final MapEntry(key: role, value: name) in _names.entries) {
    if (name.hasMatch(words)) return role.displayName;
  }
  return null;
}

/// The team this phone's board was told it meets (`NightBoard.meets`: first-time
/// play spec, 06, 24 December 2026), or null: the one role a board at rest may
/// name, in these words alone and on these players' signs alone.
FaceTeam? _met() {
  final board = find.byType(NightBoard).evaluate().firstOrNull;
  return (board?.widget as NightBoard?)?.meets;
}

Set<String> _metWords() => switch (_met()) {
  final team? => {
    team.boardTitle.text,
    for (final name in team.names) team.spokenOn(name),
  },
  null => const {},
};

/// The round role faces a night board draws outside its met team's signs.
List<String> _signsShown(WidgetTester tester) {
  final team = _met();
  return [
    for (final e in find.byType(RailFace).evaluate())
      if (e.findAncestorWidgetOfExactType<NightBoard>() != null)
        if (e.findAncestorWidgetOfExactType<FaceDownCard>() case final card
            when team == null ||
                (e.widget as RailFace).role != team.role ||
                !team.names.contains(card?.ownerName))
          'the board draws the ${(e.widget as RailFace).role.displayName} on '
              '"${card?.ownerName}", whom this phone was not told of',
  ];
}

/// What names or draws a role at [of] (the whole screen when null), one line
/// each; [outsideFaces], leaving out what a face draws (`HeldFace`). The own
/// card may name none at all; the screen, its met team ([_metWords]).
List<String> _roleShown(
  WidgetTester tester, {
  Finder? of,
  bool outsideFaces = false,
}) {
  Finder under(Finder matching) =>
      of == null ? matching : find.descendant(of: of, matching: matching);
  bool counted(Element e) =>
      !outsideFaces || e.findAncestorWidgetOfExactType<HeldFace>() == null;
  final paths = _rolePaths(ownCard.evaluate().first);
  final where = of == null ? 'the board' : 'the own card';
  final met = of == null ? _metWords() : const <String>{};
  return [
    for (final e in under(find.byType(ArtPicture)).evaluate())
      if (counted(e) && paths.contains((e.widget as ArtPicture).image.path))
        '$where draws the portrait ${(e.widget as ArtPicture).image.path}',
    for (final e in under(find.byType(RichText)).evaluate())
      if (counted(e) &&
          !met.contains((e.widget as RichText).text.toPlainText()))
        if (_named((e.widget as RichText).text.toPlainText()) case final role?)
          '$where writes "$role"',
    if (of == null) ..._signsShown(tester),
  ];
}

/// What a screen reader would say that names a role, anywhere on the screen.
List<String> _roleSpoken(WidgetTester tester) {
  final said = <String>[];
  final met = _metWords();
  void walk(SemanticsNode node) {
    final data = node.getSemanticsData();
    for (final words in [
      data.label,
      data.value,
      data.hint,
      data.tooltip,
      data.increasedValue,
      data.decreasedValue,
    ]) {
      if (met.contains(words)) continue;
      if (_named(words) case final role?) {
        said.add('a screen reader hears "$role" ("$words")');
      }
    }
    node.visitChildren((child) {
      walk(child);
      return true;
    });
  }

  for (final view in tester.binding.renderViews) {
    if (view.owner?.semanticsOwner?.rootSemanticsNode case final root?) {
      walk(root);
    }
  }
  return said;
}

/// Lifts every finger still on the glass (a held catalogue state).
Future<void> _liftEveryFinger(WidgetTester tester) async {
  final at = tester.getCenter(ownCard);
  for (var pointer = 1; pointer < tester.nextPointer; pointer++) {
    tester.binding.handlePointerEvent(
      PointerUpEvent(pointer: pointer, position: at),
    );
  }
  await tester.pump();
}

List<String> _withFix(List<String> problems) => [
  for (final p in problems)
    '${_part()}: $p. Fix: the own card lies face down (no `face`, no role in '
        'its label or hint); the role is drawn only by the held face',
];

/// The own card at rest, with no finger: a screen rule, so the sweep holds
/// it at every phone and text size. Judged by what is drawn, not by what it
/// sits in: the board draws one own card, and it is its back; no face is
/// drawn but over the screen by a `HoldToReveal` a finger holds, or by an
/// open one while the layer that puts a result away is up (`UntilTouched`);
/// nothing else names or draws a role, nor (with no face up) says one to a
/// screen reader, but the team the board meets ([_met]). A state with no own card holds here ([ownCardProblems]
/// fails a night board with none).
List<String> ownCardAtRestProblems(WidgetTester tester, Size screen) {
  final cards = ownCard.evaluate().length;
  if (cards == 0) return const [];
  final result = find.byType(UntilTouched).evaluate().isNotEmpty;
  final faces = find.byType(HeldFace).evaluate().toList();
  final up = [
    for (final face in faces)
      if (!_shownByHold(face, result: result)) face,
  ];
  final results = faces.length - up.length;
  return _withFix([
    if (cards > 1) 'the board draws $cards own cards, not one',
    ..._roleShown(tester, of: ownCard),
    for (final face in up) 'at rest a face is up: ${_drawnWhere(face)}',
    ...{
      ..._roleShown(tester, outsideFaces: results > 0),
      if (results == 0) ..._roleSpoken(tester),
    }.map((p) => 'at rest $p'),
  ]);
}

/// Whether [face] is drawn over the screen by a [HoldToReveal] (not in the
/// card's own place, under its [HoldPress]) that a finger holds, or that is
/// open while a [result] is up.
bool _shownByHold(Element face, {required bool result}) {
  var shown = false;
  face.visitAncestorElements((e) {
    if (e.widget is HoldPress) return false;
    if (e.widget case final HoldToReveal hold) {
      shown = (hold.open && result) || _held(e);
      return false;
    }
    return true;
  });
  return shown;
}

bool _held(Element hold) {
  var held = false;
  void visit(Element e) {
    if (e.widget case final HoldPress press) {
      held = held || press.held;
      return;
    }
    e.visitChildren(visit);
  }

  hold.visitChildren(visit);
  return held;
}

String _drawnWhere(Element face) {
  if (face.findAncestorWidgetOfExactType<HoldToReveal>() == null) {
    return 'a HeldFace no HoldToReveal draws';
  }
  final where = face.findAncestorWidgetOfExactType<HoldPress>() != null
      ? 'in the card\'s own place'
      : 'over the screen';
  return 'a HeldFace drawn $where with no finger down and no result up';
}

/// The own card under a finger, on the night board state just built: empty
/// when it holds, else one line each, each naming the part and the fix. A
/// board with no own card fails. It lifts the catalogue's held finger and
/// puts away an opened result: a touch rule (`TouchRule`), run on its own
/// fresh pump.
Future<List<String>> ownCardProblems(WidgetTester tester) async {
  if (ownCard.evaluate().isEmpty) {
    return _withFix(['the night board draws no own card to hold']);
  }
  final semantics = tester.ensureSemantics();
  try {
    final problems = [
      // Whatever else is up (a held face, a result opened by itself), the
      // card itself is its back.
      ..._roleShown(tester, of: ownCard),
    ];
    await _liftEveryFinger(tester);
    if (find.byType(HeldFace).evaluate().isNotEmpty) {
      // A result up by itself goes at the first touch anywhere.
      await pressAtLikeAFinger(tester, const Offset(8, 300));
      await tester.pump();
    }
    if (find.byType(HeldFace).evaluate().isNotEmpty) {
      problems.add('a held face is still up with no finger down');
    }
    problems.addAll([
      ...{
        ..._roleShown(tester),
        ..._roleSpoken(tester),
      }.map((p) => 'at rest $p'),
    ]);

    final face = tester.widget<NightBoard>(find.byType(NightBoard)).face;
    final finger = await tester.startGesture(tester.getCenter(ownCard));
    await tester.pump(HoldToReveal.holdDelay);
    await tester.pump(HoldToReveal.flip);
    final held = find.byType(HeldFace);
    if (held.evaluate().isEmpty) {
      problems.add('held, the card shows no face');
    } else {
      if (!identical(tester.widget<HeldFace>(held.first).content, face)) {
        problems.add('held, the face is not the board\'s NightBoard.face');
      }
      final name = face.pages.first.name;
      if (name != null &&
          find
              .descendant(of: held.first, matching: find.text(name))
              .evaluate()
              .isEmpty) {
        problems.add('held, the face does not write "$name"');
      }
    }
    await finger.up();
    await tester.pump();
    if (find.byType(HeldFace).evaluate().isNotEmpty) {
      problems.add('let go, the face is still up');
    }
    problems.addAll([
      ...{
        ..._roleShown(tester),
        ..._roleSpoken(tester),
      }.map((p) => 'let go, $p'),
    ]);
    return _withFix(problems);
  } finally {
    semantics.dispose();
  }
}
