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
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/design_system/night/night_board.dart';
import 'package:midnight_village/design_system/night/own_night_card.dart';
import 'package:midnight_village/design_system/primitives/art_picture.dart';
import 'package:midnight_village/design_system/primitives/hold_to_reveal.dart';
import 'package:midnight_village/design_system/skin/skin.dart';
import 'package:midnight_village/design_system/skin/werewolf_portrait.dart';

import 'contract/contract_samples.dart';
import 'finger.dart';
import 'still_screen.dart';

part 'same_for_every_role_compare.dart';
part 'same_for_every_role_frames.dart';

// What a phone draws, says and does before a hold is the same for every role
// (CLAUDE.md, hidden information): the frontend twin of the server's
// two-deals test. [sameForEveryRole] records a state under each recorded
// role's `/me/` and fails on any difference from a baseline at its table.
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

/// A part another table draws differently inside (its seats, its deck), and
/// why. It is excused only between samples recorded at different tables: its
/// own box is still compared, and at one table it is compared whole.
class Allowed {
  const Allowed(this.part, this.why);

  final Type part;
  final String why;
}

/// What changes with the table or the seat, not the role (a "d of n ready"
/// count, the clock's seconds, the player's own sigil): [read] says what it
/// is on this frame, from the state's data, never from what is drawn. Those
/// words are written as the Volatile's name wherever they appear, on either
/// phone. A part [drawnFor] says draws them (its words, or null) is recorded
/// in place by kind alone, and its insides are compared as a set: a seat's
/// part moves with the seat. Its words may never name a role.
class Volatile {
  const Volatile(this.why, {required this.read, this.drawnFor});

  final String why;
  final String? Function() read;
  final String? Function(Widget widget)? drawnFor;
}

/// The part a comparison is narrowed to, and why the rest of the screen is
/// not compared. A narrowed comparison is of the tree alone, not pixels.
class Narrowed {
  const Narrowed(this.part, this.why);

  final Type part;
  final String why;
}

/// Builds [role]'s state; what it returns puts the state away again.
typedef PumpRole =
    Future<Future<void> Function()> Function(WidgetTester tester, String role);

/// What a state must draw alike for every role, and what may differ.
class SameForEveryRole {
  const SameForEveryRole({
    required this.what,
    required this.baseline,
    required this.fix,
    this.under,
    this.acrossTables = const {},
    this.volatile = const {},
    this.noHold = const {},
  });

  /// The state, as the failure names it ("08 before a hold").
  final String what;

  /// The role every other one is compared with, when it was recorded at
  /// their table; at another table, the first recorded role there is.
  final String baseline;

  /// What the failure tells the author to do.
  final String fix;

  /// The whole screen is compared unless this narrows it.
  final Narrowed? under;
  final Map<String, Allowed> acrossTables;
  final Map<String, Volatile> volatile;

  /// Tappable parts the gestures do not hold, by the kind they stand in,
  /// each with why.
  final Map<Type, String> noHold;

  /// This comparison narrowed to [to].
  SameForEveryRole narrowed(Narrowed to) => SameForEveryRole(
    what: what,
    baseline: baseline,
    fix: fix,
    under: to,
    acrossTables: acrossTables,
    volatile: volatile,
    noHold: noHold,
  );

  /// Each allowance, Volatile, narrowing or kept hold without a reason.
  List<String> get _unexplained => [
    for (final MapEntry(:key, :value) in acrossTables.entries)
      if (value.why.trim().isEmpty) 'the allowance "$key" has no reason',
    for (final MapEntry(:key, :value) in volatile.entries)
      if (value.why.trim().isEmpty) 'the Volatile "$key" has no reason',
    if (under case final n? when n.why.trim().isEmpty)
      'the narrowing to ${n.part} has no reason',
    for (final MapEntry(:key, :value) in noHold.entries)
      if (value.trim().isEmpty) 'the kept hold on $key has no reason',
  ];

  /// The baseline [role] is compared with among [roles]: [baseline] at its
  /// own table, else the first of [roles] recorded there (or, for that first
  /// one, [baseline] across the tables).
  String baselineFor(String role, List<String> roles) {
    final table = _tableOf(role);
    if (_tableOf(baseline) == table) return baseline;
    final first = roles.firstWhere((r) => _tableOf(r) == table);
    return first == role ? baseline : first;
  }
}

/// The baselines' runs, by comparison, case, role, tables and gesture.
final _baselines = <String?, _Run>{};

/// The game a recorded `/me/` is from (null: a sample of no game).
String? _tableOf(String role) {
  try {
    return ContractSamples.map('http/game/$role')['game_id'] as String?;
  } on ArgumentError {
    return null;
  }
}

/// For each of [roles] but [SameForEveryRole.baseline], a test that builds
/// the state of its baseline ([SameForEveryRole.baselineFor]) and then its
/// own ([pump]), records every frame until the screen is at rest (the rest
/// rule, `still_screen.dart`) and fails on any difference. With [gestures],
/// it then does a short tap and a hold on each tappable part, each on the
/// state built afresh, and compares again. [everyFrame] runs at each step;
/// [label] names the case in the test's name.
void sameForEveryRole(
  SameForEveryRole same, {
  required Iterable<String> roles,
  required PumpRole pump,
  String label = '',
  bool gestures = false,
  void Function(Duration at)? everyFrame,
}) {
  final all = roles.toList();
  final others = all.where((r) => r != same.baseline).toList();
  if (others.isEmpty) {
    test('${same.what}$label: compares something', () {
      fail(
        '${same.what}$label: no role but the baseline (${same.baseline}) to '
        'compare: give it the recorded roles',
      );
    });
    return;
  }
  for (final role in others) {
    final base = same.baselineFor(role, all);
    testWidgets('${same.what}$label: $role draws as $base, '
        'every frame', (tester) async {
      if (same._unexplained case final why when why.isNotEmpty) {
        fail('${same.what}: ${why.join('; ')}: say why or take it off');
      }
      final across = _tableOf(role) != _tableOf(base);
      final semantics = tester.ensureSemantics();
      final recorder = _Recorder(tester, same, across: across)..listen();
      try {
        // A baseline's runs are the same in every test that compares with
        // it: recorded once.
        Future<_Run> of(String r, [_Gesture? gesture]) async {
          final key = r == base
              ? '${identityHashCode(same)}$label|$r|$across|${gesture?.said}'
              : null;
          if (_baselines[key] case final known?) return known;
          final run = await recorder.run(
            r,
            pump,
            everyFrame: everyFrame,
            gesture: gesture,
          );
          if (key != null) _baselines[key] = run;
          return run;
        }

        final opening = await of(base);
        same._expectSame(await of(role), opening, role, base, across: across);
        if (!gestures) return;
        final targets = opening.targets;
        same._expectHoldsKept(targets);
        for (final (i, t) in targets.indexed) {
          for (final hold in [false, if (!t.kept) true]) {
            final g = _Gesture(i, t.name, hold: hold);
            final b = await of(base, g);
            same._expectSame(
              await of(role, g),
              b,
              role,
              base,
              across: across,
              after: g.said,
            );
          }
        }
      } finally {
        recorder.stop();
        semantics.dispose();
      }
    });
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

/// What names or draws a role at [of] (the whole screen when null), one line
/// each.
List<String> _roleShown(WidgetTester tester, {Finder? of}) {
  Finder under(Finder matching) =>
      of == null ? matching : find.descendant(of: of, matching: matching);
  final paths = _rolePaths(ownCard.evaluate().first);
  final where = of == null ? 'the board' : 'the own card';
  return [
    for (final e in under(find.byType(ArtPicture)).evaluate())
      if (paths.contains((e.widget as ArtPicture).image.path))
        '$where draws the portrait ${(e.widget as ArtPicture).image.path}',
    for (final e in under(find.byType(RichText)).evaluate())
      if (_named((e.widget as RichText).text.toPlainText()) case final role?)
        '$where writes "$role"',
  ];
}

/// What a screen reader would say that names a role, anywhere on the screen.
List<String> _roleSpoken(WidgetTester tester) {
  final said = <String>[];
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

/// The rule on the state just built: empty when it holds, else one line each,
/// each naming the part and the fix. A state with no own card holds.
Future<List<String>> ownCardProblems(WidgetTester tester) async {
  if (ownCard.evaluate().isEmpty) return const [];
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
    await tester.pump(HoldToReveal.revealedAfter);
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
    return [
      for (final p in problems)
        '${_part()}: $p. Fix: the own card lies face down (no `face`, no role in '
            'its label or hint); the role is drawn only by the held face',
    ];
  } finally {
    semantics.dispose();
  }
}
