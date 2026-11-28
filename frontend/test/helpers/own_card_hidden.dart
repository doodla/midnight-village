// Guard file: a change here needs its line in the pull request (tool/guard_edits.py).
import 'dart:io';

import 'package:flutter/rendering.dart';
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

import 'finger.dart';

// The own card on the night board lies face down (owner, 28 November 2026:
// "I remember saying the own role card should be hidden as well"): at rest no
// role's portrait or name is drawn or spoken anywhere on the board, a hold on
// the card shows the board's held face, and letting go hides it again.

const _file = 'lib/design_system/night/own_night_card.dart';

/// Where the own card is declared, as `file:line` (the tests run in frontend/).
String _part() {
  final lines = File(_file).readAsLinesSync();
  final at = lines.indexWhere((l) => l.startsWith('class OwnNightCard '));
  return 'frontend/$_file:${at + 1}: OwnNightCard';
}

/// The board's own card, or nothing (a state without one).
Finder get ownCard => find.byKey(OwnNightCard.boardKey);

/// Every role portrait the skin can draw, by path.
Set<String> _rolePaths(Element at) => {
  for (final role in RoleId.values)
    for (final wolf in WerewolfPortrait.values)
      at.skin.art.role(role, wolf: wolf).path,
};

final _names = {
  for (final role in RoleId.values)
    role: RegExp('\\b${RegExp.escape(role.displayName)}\\b'),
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
