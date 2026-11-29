// Guard file: a change here needs its line in the pull request (tool/guard_edits.py).
import 'dart:io';

import 'package:flutter/foundation.dart' show listEquals;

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

import 'contract/contract_samples.dart';
import 'finger.dart';

// What a phone draws where a role must not show is the same for every role
// (CLAUDE.md, hidden information): the frontend twin of the server's
// two-deals test. [sameForEveryRole] records a state under each recorded
// role's `/me/` and fails on any difference from a baseline role that is not
// on its named allow-list. [ownCardProblems] holds the night board's own card
// to its face down rule (owner, 28 November 2026: "I remember saying the own
// role card should be hidden as well").

/// The recorded `/me/` samples whose name starts with [prefix]
/// (`me_discussion_`: one per role and night the server records), by name.
List<String> recordedRoles(String prefix) => [
  for (final s in ContractSamples.index)
    if (s.isHttp && s.status == 200 && s.name.startsWith('http/game/$prefix'))
      s.name.substring('http/game/'.length),
];

/// A part another role may draw differently inside, and why: its own box
/// (kind, size, place, fade) is still compared, its insides are not.
class Allowed {
  const Allowed(this.part, this.why);

  final Type part;
  final String why;
}

/// Words or a picture that change with the table or the seat, not the role
/// (a "d of n ready" count, the player's own sigil): [read] says what they
/// are on this frame, from the state's data, never from what is drawn; they
/// are written as their name wherever they appear. The part [drawnBy] picks
/// is recorded by kind alone (its width follows the words).
class Volatile {
  const Volatile(this.why, {required this.read, this.drawnBy});

  final String why;
  final String? Function() read;
  final bool Function(Widget widget, String words)? drawnBy;
}

/// Builds [role]'s state; what it returns puts the state away again.
typedef PumpRole =
    Future<Future<void> Function()> Function(WidgetTester tester, String role);

/// What a state must draw alike for every role, and what may differ.
class SameForEveryRole {
  const SameForEveryRole({
    required this.what,
    required this.under,
    required this.baseline,
    required this.fix,
    this.allowed = const {},
    this.volatile = const {},
  });

  /// The state, as the failure names it ("08 before a hold").
  final String what;

  /// The widget whose insides are compared.
  final Type under;

  /// The role every other is compared with.
  final String baseline;

  /// What the failure tells the author to do.
  final String fix;
  final Map<String, Allowed> allowed;
  final Map<String, Volatile> volatile;

  /// Every frame from now until [through] has gone by, 16 ms apart, as
  /// recorded pictures; [everyFrame] runs on each after the first.
  Future<List<List<String>>> record(
    WidgetTester tester, {
    Duration through = Duration.zero,
    void Function(Duration at)? everyFrame,
  }) async {
    const frame = Duration(milliseconds: 16);
    final frames = [_picture()];
    for (var t = Duration.zero; t < through; t += frame) {
      await tester.pump(frame);
      everyFrame?.call(t);
      frames.add(_picture());
    }
    return frames;
  }

  /// One frame: for each element under [under], depth first, its kind; a
  /// box's size and where three of its corners are drawn (every move, turn
  /// and scale); every fade and offstage; every text with its colour and
  /// size; every spoken label, value, hint and tooltip; every picture and
  /// paint. Lines are `depth|kind|what`.
  List<String> _picture() {
    final roots = find.byType(under).evaluate();
    if (roots.isEmpty) return const ['0|nothing|'];
    final words = {
      for (final MapEntry(:key, :value) in volatile.entries)
        if (value.read() case final w? when w.isNotEmpty) key: w,
    };
    String plain(String? s) {
      if (s == null) return '';
      var out = s;
      for (final MapEntry(:key, :value) in words.entries) {
        out = out.replaceAll(value, '<$key>');
      }
      return out.replaceAll(RegExp('#[0-9a-f]{5}'), '#');
    }

    final origin = _corner(roots.first.renderObject, Offset.zero);
    final out = <String>[];
    void walk(Element e, int depth) {
      final w = e.widget;
      final kind = w.runtimeType.toString();
      for (final MapEntry(:key, :value) in volatile.entries) {
        if (words[key] case final said?
            when value.drawnBy?.call(w, said) ?? false) {
          out.add('$depth|$kind|<$key>');
          return;
        }
      }
      final what = StringBuffer();
      final object = e is RenderObjectElement ? e.renderObject : null;
      if (object is RenderBox && object.hasSize && object.attached) {
        final s = object.size;
        String at(Offset p) {
          final o = _corner(object, p) - origin;
          return '(${o.dx.toStringAsFixed(1)}, ${o.dy.toStringAsFixed(1)})';
        }

        what.write(
          '${s.width.toStringAsFixed(1)}x${s.height.toStringAsFixed(1)} '
          'at ${at(Offset.zero)} ${at(Offset(s.width, 0))} '
          '${at(Offset(0, s.height))}; ',
        );
      }
      if (object case RenderOpacity(:final opacity)) {
        what.write('fade ${opacity.toStringAsFixed(3)}; ');
      }
      if (object case RenderAnimatedOpacityMixin(:final opacity)) {
        what.write('fade ${opacity.value.toStringAsFixed(3)}; ');
      }
      if (object case RenderOffstage(:final offstage) when offstage) {
        what.write('offstage; ');
      }
      if (object?.debugSemantics case final node?) {
        final d = node.getSemanticsData();
        what.write(
          'heard "${plain(d.label)}" "${plain(d.value)}" "${plain(d.hint)}" '
          '"${plain(d.tooltip)}"; ',
        );
      }
      switch (w) {
        case RichText(:final text):
          what.write('text "${plain(text.toPlainText())}"');
          text.visitChildren((span) {
            if (span case TextSpan(:final style?)) {
              what.write(
                ' ${style.color?.toARGB32().toRadixString(16)}'
                ' ${style.fontSize} ${style.fontWeight?.value}',
              );
            }
            return true;
          });
          what.write('; ');
        case Semantics(:final properties):
          what.write(
            'says "${plain(properties.label)}" "${plain(properties.value)}" '
            '"${plain(properties.hint)}" "${plain(properties.tooltip)}"; ',
          );
        case ArtPicture(:final image):
          what.write('art ${plain(image.path)}; ');
        case Image(:final image):
          what.write('picture ${plain('$image')}; ');
        case CustomPaint(:final painter, :final foregroundPainter):
          what.write(
            'paints ${painter.runtimeType} ${foregroundPainter.runtimeType}; ',
          );
        case DecoratedBox(:final decoration):
          what.write('${plain('$decoration')}; ');
        case ColoredBox(:final color):
          what.write('colour ${color.toARGB32().toRadixString(16)}; ');
      }
      out.add('$depth|$kind|$what');
      for (final a in allowed.values) {
        if (w.runtimeType == a.part) return;
      }
      e.visitChildren((child) => walk(child, depth + 1));
    }

    for (final root in roots) {
      walk(root, 0);
    }
    return out;
  }

  /// Fails, naming the role, the frame and what differed, when [mine]
  /// (recorded under [role]) is not [base] (under [baseline]); or when the
  /// comparison saw nothing, or an allowance matches nothing in it.
  void expectSame(
    List<List<String>> mine,
    List<List<String>> base,
    String role,
  ) {
    if (base.every((f) => f.length == 1 && f.single == '0|nothing|')) {
      fail('$what: no $under in any frame of $baseline: nothing was compared');
    }
    final kinds = {for (final f in base) ...f.map((l) => l.split('|')[1])};
    for (final MapEntry(:key, :value) in allowed.entries) {
      if (!kinds.contains('${value.part}')) {
        fail(
          '$what: the allowance "$key" (${value.part}) is drawn in no frame '
          'of $baseline: take it off',
        );
      }
    }
    final differing = [
      for (var i = 0; i < mine.length || i < base.length; i++)
        if (i >= mine.length ||
            i >= base.length ||
            !listEquals(mine[i], base[i]))
          i,
    ];
    if (differing.isEmpty) return;
    final i = differing.first;
    final at = 'frame $i (${i * 16} ms)';
    if (i >= mine.length || i >= base.length) {
      fail(
        '$what differs by role: $role has ${mine.length} frames, $baseline '
        '${base.length}. Fix: $fix',
      );
    }
    final (a, b) = (mine[i], base[i]);
    String line(List<String> f, int j) =>
        j < f.length ? f[j].split('|').skip(1).join(': ') : '(nothing more)';
    final lines = [
      for (var j = 0; j < a.length || j < b.length; j++)
        if (j >= a.length || j >= b.length || a[j] != b[j]) j,
    ];
    fail(
      '$what differs by role: $role against $baseline, $at '
      '(${differing.length} frames differ; ${a.length} lines against '
      '${b.length}):\n'
      '${[for (final j in lines.take(3)) '  under ${_path(b.length > j ? b : a, j)}:\n'
            '    $role: ${line(a, j)}\n'
            '    $baseline: ${line(b, j)}\n'].join()}'
      'Fix: $fix',
    );
  }
}

Offset _corner(RenderObject? object, Offset p) => object is RenderBox
    ? MatrixUtils.transformPoint(object.getTransformTo(null), p)
    : Offset.zero;

/// The kinds above line [at] of [frame], from the top.
String _path(List<String> frame, int at) {
  if (at >= frame.length) return '${frame.first.split('|')[1]} (its end)';
  final path = <String>[];
  var depth = int.parse(frame[at].split('|')[0]);
  for (var k = at - 1; k >= 0 && depth > 0; k--) {
    final [d, kind, ...] = frame[k].split('|');
    if (int.parse(d) < depth) {
      path.insert(0, kind);
      depth = int.parse(d);
    }
  }
  return [
    ...path.take(2),
    if (path.length > 6) '...',
    ...path.skip(path.length > 6 ? path.length - 4 : 2),
  ].join(' > ');
}

/// For each of [roles] but [SameForEveryRole.baseline], a test that builds
/// the baseline's state and then that role's ([pump]), does [act] (a
/// gesture, whose finger is lifted after), records every frame [through]
/// and fails on any difference. [label] names the case in the test's name.
void sameForEveryRole(
  SameForEveryRole same, {
  required Iterable<String> roles,
  required PumpRole pump,
  String label = '',
  Duration through = Duration.zero,
  Future<TestGesture?> Function(WidgetTester tester)? act,
  void Function(Duration at)? everyFrame,
}) {
  for (final role in roles.where((r) => r != same.baseline)) {
    testWidgets('${same.what}$label: $role draws as ${same.baseline}, '
        'every frame', (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        Future<List<List<String>>> of(String r) async {
          final close = await pump(tester, r);
          final finger = await act?.call(tester);
          final frames = await same.record(
            tester,
            through: through,
            everyFrame: everyFrame,
          );
          await finger?.up();
          await close();
          return frames;
        }

        final base = await of(same.baseline);
        same.expectSame(await of(role), base, role);
      } finally {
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
