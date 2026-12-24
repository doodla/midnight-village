import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/design_system/primitives/board_pieces.dart';
import 'package:midnight_village/design_system/primitives/death_mark.dart';
import 'package:midnight_village/design_system/primitives/end_lantern.dart';
import 'package:midnight_village/design_system/primitives/layered_art.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/primitives/sliced_art.dart';
import 'package:midnight_village/design_system/primitives/twine.dart';
import 'package:midnight_village/features/game/domain/end_reveal.dart';
import 'package:midnight_village/features/game/domain/game_outcome.dart';
import 'package:midnight_village/features/game/presentation/end/end_board_view.dart';
import 'package:midnight_village/features/game/presentation/end/end_cards.dart';
import 'package:midnight_village/features/game/presentation/end/end_reveal.dart';
import 'package:midnight_village/features/game/presentation/end/end_reveal_stage.dart';

import '../../../../test_screens/end_board_pages.dart' show endTen;
import '../../../../test_screens/reading_floor.dart';
import '../../../helpers/end_board_plans.dart' show endThreeDead;
import '../../../helpers/end_board_pump.dart';
import '../../../helpers/outcome_samples.dart';
import '../../../helpers/finger.dart';

// The end board's reveal on a fake clock (docs/specs/frontend/end-board.md,
// section 8; the timeline itself is end_reveal_test.dart in domain/): each
// beat at its time; no role or team drawn before that friend's own face; a
// real touch settles it at any time and still reaches the control under it;
// with motion off the same news in still pictures; a screen reader and a late
// open get the settled board; a knock per HANGED (none for a card turning);
// nothing below the reading floor at any frame; every back one size on screen
// at frame one; and a frame of it builds nothing, lays nothing out, and
// paints the paper that holds still once.

late List<String> _buzzes;

const _thud = 'HapticFeedbackType.mediumImpact';
const _light = 'HapticFeedbackType.lightImpact';
const _frame = Duration(milliseconds: 17);

/// Every ending: one hanged (a Werewolf, the Tanner), two, the Hunter and the
/// friend taken, nobody, ten friends with long names.
final _endings = <String, Map<String, dynamic> Function()>{
  'one hanged': () => recordedResults('results_moved_dead_card'),
  'the Tanner': () => recordedResults('results_tanner_alone'),
  'the Hunter': () => recordedResults('results'),
  'nobody': () => recordedResults('results_nobody_dies'),
  'a tie': () => recordedResults('results_tie'),
  'ten': endTen,
  for (final e in endThreeDead().entries) e.key: () => e.value,
};

const _sizes = [Size(320, 454), Size(360, 560), Size(375, 553), Size(411, 915)];

Future<EndRevealDriver?> _pump(
  WidgetTester tester,
  String sample, {
  bool reveal = true,
  bool reduceMotion = false,
  VoidCallback? onPlayAgain,
  Size screen = const Size(390, 844),
  Map<String, dynamic>? results,
}) async {
  _listen(tester);
  tester.view.physicalSize = screen;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await pumpEndBoardOn(
    tester,
    results ?? recordedResults(sample),
    reveal: reveal,
    reduceMotion: reduceMotion,
    onPlayAgain: onPlayAgain,
  );
  return _driver(tester);
}

void _listen(WidgetTester tester) {
  _buzzes = [];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async {
      if (call.method == 'HapticFeedback.vibrate') {
        _buzzes.add(call.arguments as String);
      }
      return null;
    },
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    ),
  );
}

EndRevealDriver? _driver(WidgetTester tester) =>
    tester.widget<EndRevealScope>(find.byType(EndRevealScope)).driver;

Finder get _backs => find.byType(BoardCardBack);
Finder get _stamp => find.byType(InkStamp);

/// Whether [e] is painted now: no reveal piece above it is at opacity 0 (the
/// reveal keeps both sides of a card built, and paints one).
bool _painted(Element e) {
  var painted = true;
  e.visitAncestorElements((a) {
    final w = a.widget;
    if (w is RevealPaint && (w.opacity?.call() ?? 1) <= 0) painted = false;
    return painted;
  });
  return painted;
}

/// How many of [f] are painted now.
int _seen(Finder f) => f.evaluate().where(_painted).length;

/// Plays the clock on to [t] from where it stands.
Future<void> _to(WidgetTester tester, Duration t) async {
  final now = _driver(tester)!.played;
  if (t > now) await tester.pump(t - now);
}

/// Plays the clock on to [t] a frame at a time, as a phone that is awake.
Future<void> _play(WidgetTester tester, Duration t) async {
  for (var at = _driver(tester)!.played + _frame; at < t; at += _frame) {
    await _to(tester, at);
  }
  await _to(tester, t);
}

/// How large [e]'s render box is drawn on the screen, untilted: its size times
/// the scale of every transform on the way (the reveal's paint-time ones too).
Size _onScreen(Element e) {
  final box = e.renderObject! as RenderBox;
  final m = box.getTransformTo(null).storage;
  return Size(
    box.size.width * Offset(m[0], m[1]).distance,
    box.size.height * Offset(m[4], m[5]).distance,
  );
}

/// How much of the banner is open: 0 furled, 1 whole.
double _bannerOpen(WidgetTester tester) {
  final clip = tester.widget<ClipRect>(
    find
        .ancestor(of: find.byType(BannerSlice), matching: find.byType(ClipRect))
        .first,
  );
  final size = tester.getSize(find.byType(BannerSlice));
  return clip.clipper!.getClip(size).bottom / size.height;
}

/// Whose card [e], a piece of the board, is: a player's, in its slot or up
/// big; null for a center card.
int? _cardOf(Element e) =>
    e.findAncestorWidgetOfExactType<EndCardView>()?.card.id ??
    e.findAncestorWidgetOfExactType<RevealHanged>()?.card.id;

final _roleNames = [for (final id in RoleId.values) id.displayName];

/// The twin of the dead card [id].
RevealHanged _twin(WidgetTester tester, int id) => tester
    .widgetList<RevealHanged>(find.byType(RevealHanged))
    .firstWhere((w) => w.card.id == id);

/// Where the twin of [id] is drawn: its turning card, under its own moving
/// paint.
Size _twinOnScreen(WidgetTester tester, int id) => _onScreen(
  find
      .descendant(
        of: find.byWidget(_twin(tester, id)),
        matching: find.byType(RevealTurn),
      )
      .evaluate()
      .first,
);

/// The box round [f] on the screen, turned as it is (`tester.getRect` takes
/// two of its corners only).
Rect _around(WidgetTester tester, Finder f) {
  final box = tester.renderObject<RenderBox>(f);
  return MatrixUtils.transformRect(
    box.getTransformTo(null),
    Offset.zero & box.size,
  );
}

Finder _turning(WidgetTester tester, int id) => find
    .descendant(
      of: find.byWidget(_twin(tester, id)),
      matching: find.byType(RevealTurn),
    )
    .first;

Rect _twinRect(WidgetTester tester, int id) =>
    _around(tester, _turning(tester, id));

RenderBox _boxOf(WidgetTester tester, Finder f) =>
    tester.renderObject<RenderBox>(f);

/// HANGED's plate on the card of [id], turned as it is.
Finder _plateOf(int id) => find
    .descendant(
      of: find.descendant(
        of: find.byWidgetPredicate((w) => w is RevealStamp && w.card.id == id),
        matching: _stamp,
      ),
      matching: find.byType(DecoratedBox),
    )
    .first;

/// The box round [a] as [b] sees it, in its own coordinates.
Rect _within(RenderBox a, RenderBox b) => MatrixUtils.transformRect(
  Matrix4.inverted(b.getTransformTo(null))..multiply(a.getTransformTo(null)),
  Offset.zero & a.size,
);

/// The upright box round [a] on the screen.
Rect _upright(RenderBox a) =>
    MatrixUtils.transformRect(a.getTransformTo(null), Offset.zero & a.size);

/// Whether two boxes, each turned its own way, lie over each other (one on its
/// edge has no inside to measure in: the boxes round them say it first).
bool _touch(RenderBox a, RenderBox b) =>
    _upright(a).overlaps(_upright(b)) &&
    _within(a, b).overlaps((Offset.zero & b.size).deflate(0.5)) &&
    _within(b, a).overlaps((Offset.zero & a.size).deflate(0.5));

/// A real finger: down, a frame (the touch settles the board, which builds
/// again), then up.
Future<void> _press(WidgetTester tester, Finder target) async {
  final gesture = await tester.startGesture(tester.getCenter(target));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
  await gesture.up();
  await tester.pump();
}

void main() {
  testWidgets('one hanged: up big face down, HANGED on its back with the '
      'knock, then face up and the banner, then every card turned and the '
      'board settled', (tester) async {
    final driver = (await _pump(tester, 'results_moved_dead_card'))!;
    final r = driver.reveal!;
    // Frame one: every card face down in place (and the three in the middle),
    // the banner still furled.
    final cards =
        (recordedResults('results_moved_dead_card')['players'] as List).length;
    expect(_seen(_backs), cards + 3);
    expect(_seen(_stamp), 0);
    expect(_buzzes, isEmpty);

    // The hanged card up and big, still face down; nothing stamped yet.
    await _to(tester, r.of(RevealBeat.lift)!.end);
    expect(find.byType(RevealHanged), findsOneWidget);
    expect(_seen(_backs), cards + 3, reason: 'nobody is face up yet');
    expect(_seen(_stamp), 0);

    // HANGED lands on its back: the knock, a thud.
    await _to(tester, r.knocks.single);
    expect(_seen(_backs), cards + 3);
    expect(_seen(_stamp), 1);
    expect(_buzzes, [_thud]);

    // Then it turns, and only then the banner opens.
    await _to(tester, r.turnOf(r.dead.single).end);
    expect(_seen(_backs), cards + 3 - 1, reason: 'the hanged is face up');
    expect(_seen(_stamp), 1);
    expect(_bannerOpen(tester), 0);
    await _to(tester, r.of(RevealBeat.banner)!.end);
    expect(_bannerOpen(tester), 1);

    // The rows turn while the hanged goes back; then all settles.
    await _to(tester, r.of(RevealBeat.drop)!.end);
    expect(_seen(_backs), lessThan(cards + 2));
    await _to(tester, r.total);
    await tester.pump(_frame);
    expect(_driver(tester), isNull, reason: 'settled');
    expect(_backs, findsNothing);
    expect(_stamp, findsNothing);
    expect(_buzzes, hasLength(1), reason: 'no vibration on a card turning');
  });

  testWidgets('the Hunter: HANGED and the knock for the Hunter alone, then the '
      'friend taken comes up beside, both up together', (tester) async {
    final r = (await _pump(tester, 'results'))!.reveal!;
    final [hunter, taken] = r.dead;
    await _to(tester, r.knocks.single);
    expect(_buzzes, [_thud]);
    expect(_seen(_stamp), 1);
    expect(_driver(tester)!.isUp(hunter), isTrue);
    expect(_driver(tester)!.isUp(taken), isFalse);
    await _to(tester, r.turnOf(taken).end);
    expect(_seen(_stamp), 1, reason: 'the Hunter alone was hanged');
    await _to(tester, r.of(RevealBeat.drop, card: hunter)!.start);
    expect(_seen(_stamp), 1, reason: 'until both cards go home');
    expect(_driver(tester)!.isUp(hunter), isTrue);
    expect(_driver(tester)!.isUp(taken), isTrue);
    expect(
      _twinRect(tester, hunter).overlaps(_twinRect(tester, taken)),
      isFalse,
    );
    await _to(tester, r.total);
    await tester.pump(_frame);
    expect(_buzzes, [_thud]);
  });

  testWidgets('two hanged: both up big together, each with HANGED and its '
      'knock', (tester) async {
    for (final screen in const [Size(360, 560), Size(411, 915)]) {
      final r = (await _pump(tester, 'results_tie', screen: screen))!.reveal!;
      await _play(tester, r.knocks.last);
      expect(_buzzes, [_thud, _thud]);
      expect(_seen(_stamp), 2);
      final [one, two] = [for (final id in r.dead) _twinRect(tester, id)];
      expect(one.overlaps(two), isFalse, reason: '$screen');
      expect(one.width, closeTo(two.width, 1));
      await tester.pumpWidget(const SizedBox());
    }
  });

  for (final still in [false, true]) {
    for (final MapEntry(key: name, value: results) in _endings.entries) {
      testWidgets('$name${still ? ', motion off' : ''}: no role and no team is '
          'drawn before that friend\'s own card shows its face', (
        tester,
      ) async {
        await _pump(tester, '', results: results(), reduceMotion: still);
        final driver = _driver(tester)!;
        final r = driver.reveal!;
        final turned = <int>{};
        var middle = false;
        for (var t = Duration.zero; t < r.total; t += _frame) {
          await _to(tester, t);
          for (final span in r.all(RevealBeat.turn)) {
            if (span.at(driver.now) > 0) turned.add(span.card!);
          }
          middle |= driver.at(RevealBeat.middle) > 0;
          final allTurned =
              turned.length == r.all(RevealBeat.turn).length && middle;
          final at = '${t.inMilliseconds} ms';
          // Whose face is drawn: that card has begun its turn.
          for (final e in find.byType(BoardCard).evaluate().where(_painted)) {
            final id = _cardOf(e);
            expect(
              id == null ? middle : turned.contains(id),
              isTrue,
              reason: '$at: the face of ${id ?? 'a center card'}',
            );
          }
          // A role's name is drawn on a face, or once every face is up.
          for (final e in find.byType(RichText).evaluate().where(_painted)) {
            final words = (e.widget as RichText).text.toPlainText();
            if (!_roleNames.any(words.contains)) continue;
            if (e.findAncestorWidgetOfExactType<BoardCard>() != null) continue;
            if (e.findAncestorWidgetOfExactType<BannerSlice>() != null) {
              continue;
            }
            expect(allTurned, isTrue, reason: '$at: "$words"');
          }
          // The banner tells who won: every death shows its face first.
          if (_bannerOpen(tester) > 0) {
            expect(turned, containsAll(r.dead), reason: '$at: the banner');
          }
          // So do the lantern's pools and the winners' size.
          for (final kind in [RevealBeat.pool, RevealBeat.grow]) {
            if (driver.at(kind) > 0) {
              expect(allTurned, isTrue, reason: '$at: ${kind.name}');
            }
          }
        }
        expect(turned, hasLength(r.all(RevealBeat.turn).length));
      });
    }
  }

  for (final still in [false, true]) {
    for (final at in const [0, 60, 150, 299, 520, 710, 830, 1200, 1600, 1900]) {
      testWidgets('a touch anywhere at $at ms${still ? ', motion off,' : ''} '
          'settles the board in one frame, with the one knock if it had not '
          'come', (tester) async {
        await _pump(tester, 'results_moved_dead_card', reduceMotion: still);
        await _play(tester, Duration(milliseconds: at));
        expect(_driver(tester), isNotNull);
        await pressAtLikeAFinger(tester, const Offset(195, 400));
        await tester.pump();
        expect(_driver(tester), isNull);
        expect(_backs, findsNothing);
        expect(_buzzes, [_thud]);
        await tester.pump(const Duration(seconds: 3));
        expect(_buzzes, hasLength(1));
      });
    }
  }

  // A real finger: down, frames, up. The touch-down settles the board and it
  // builds again before the finger lifts; the control under it must still be
  // the one that was touched (`tester.tap` pumps no frame between down and
  // up, so it could not see a control rebuilt under the finger).
  for (final still in [false, true]) {
    for (final at in const [0, 100, 280, 900, 1700]) {
      testWidgets('Play again works with a real finger at $at ms of the '
          'reveal${still ? ', motion off' : ''}', (tester) async {
        var played = 0;
        await _pump(
          tester,
          'results_moved_dead_card',
          onPlayAgain: () => played++,
          reduceMotion: still,
        );
        if (at > 0) await tester.pump(Duration(milliseconds: at));
        expect(_driver(tester), isNotNull);
        await _press(tester, find.text(EndCopy.playAgain));
        expect(played, 1);
        expect(_driver(tester), isNull, reason: 'the touch settled it too');
      });
    }
  }

  testWidgets('nothing on the board is drawn below the reading floor at any '
      'frame of any reveal: names stay at their size', (tester) async {
    for (final (name, results) in [
      ('one hanged', recordedResults('results_moved_dead_card')),
      ('the Hunter', recordedResults('results')),
      ('nobody', recordedResults('results_nobody_dies')),
      ('a tie', recordedResults('results_tie')),
      ('ten', endTen()),
    ]) {
      await _pump(tester, '', results: results);
      final r = _driver(tester)!.reveal!;
      for (
        var t = Duration.zero;
        t < r.total;
        t += const Duration(milliseconds: 17)
      ) {
        await _to(tester, t);
        expect(
          readingFloorBreaches(tester),
          isEmpty,
          reason: '$name at ${t.inMilliseconds} ms',
        );
      }
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('the guard sees the reveal\'s paint-time transforms', (
    tester,
  ) async {
    final r = (await _pump(tester, 'results_moved_dead_card'))!.reveal!;
    await _to(tester, r.knocks.single);
    final id = r.dead.single;
    final drawn = _twinOnScreen(tester, id);
    // The twin is laid out at its slot and drawn big: what the screen shows.
    expect(drawn.width, closeTo(r.big[id]!.first.width, 1));
  });

  testWidgets('frame one: every back has one portrait size on the screen, the '
      'hanged one too', (tester) async {
    for (final sample in [
      'results_moved_dead_card',
      'results',
      'results_tie',
    ]) {
      await _pump(tester, sample);
      final portraits = [
        for (final e in _backs.evaluate().where(_painted))
          for (final p
              in find
                  .descendant(
                    of: find.byWidget(e.widget),
                    matching: find.byType(ClipRRect),
                  )
                  .evaluate())
            _onScreen(p),
      ];
      final board = portraits.where((p) => p.width > 50).toList();
      expect(board, isNotEmpty);
      for (final p in board) {
        expect(p.width, closeTo(board.first.width, 0.5), reason: sample);
        expect(p.height, closeTo(board.first.height, 0.5), reason: sample);
      }
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('HANGED lands as wide as the card across the lower part of its '
      'back; it covers no name and no role name once the face is up, nor the '
      'eyes; whole on the board, and two never touch', (tester) async {
    for (final screen in const [
      Size(320, 454),
      Size(360, 560),
      Size(375, 553),
      Size(360, 780),
      Size(390, 844),
      Size(411, 915),
    ]) {
      for (final MapEntry(key: name, value: results) in _endings.entries) {
        final r = (await _pump(
          tester,
          '',
          results: results(),
          screen: screen,
        ))!.reveal!;
        final window = tester.getRect(find.byType(EndBoardWindow));
        final off = r.of(RevealBeat.unstamp);
        final play = tester.getRect(find.byType(PrimaryButton)).top;
        for (final RevealSpan(card: id!) in r.all(RevealBeat.stamp)) {
          await _to(tester, r.of(RevealBeat.stamp, card: id)!.end);
          final card = _boxOf(tester, _turning(tester, id));
          final plate = _boxOf(tester, _plateOf(id));
          final lies = _within(plate, card);
          expect(
            lies.width,
            greaterThan(0.75 * card.size.width),
            reason: '$name at $screen: $lies on ${card.size}',
          );
          expect(lies.top, greaterThan(card.size.height / 2));
          expect(lies.bottom, lessThan(card.size.height));
        }
        for (
          var t = r.all(RevealBeat.stamp).firstOrNull?.end ?? r.total;
          t < (off?.start ?? r.total);
          t += _frame
        ) {
          await _to(tester, t);
          final at = '$name at $screen, ${t.inMilliseconds} ms';
          final plates = <int, RenderBox>{};
          for (final RevealSpan(card: id!) in r.all(RevealBeat.stamp)) {
            if (t < r.of(RevealBeat.stamp, card: id)!.end) continue;
            final plate = _boxOf(tester, _plateOf(id));
            final around = _around(tester, _plateOf(id));
            expect(around.top, greaterThan(window.top), reason: at);
            expect(around.left, greaterThan(0), reason: at);
            expect(around.right, lessThan(screen.width), reason: at);
            expect(around.bottom, lessThan(play), reason: at);
            for (final other in plates.values) {
              expect(_touch(plate, other), isFalse, reason: 'two, $at');
            }
            plates[id] = plate;
          }
          for (final id in r.dead) {
            final turn = r.turnOf(id).at(t);
            if (turn > 0 && turn < 1) continue;
            final words = find.descendant(
              of: _turning(tester, id),
              matching: find.byType(RichText),
            );
            for (final e in words.evaluate().where(_painted)) {
              final word = (e.widget as RichText).text.toPlainText();
              for (final MapEntry(:key, value: plate) in plates.entries) {
                // On its way up it passes in front of those before it.
                if (t < r.of(RevealBeat.lift, card: id)!.end &&
                    r.dead.indexOf(key) < r.dead.indexOf(id)) {
                  continue;
                }
                expect(
                  _touch(plate, e.renderObject! as RenderBox),
                  isFalse,
                  reason: 'HANGED over "$word", $at',
                );
              }
            }
            if (turn < 1) continue;
            final card = _boxOf(tester, _turning(tester, id));
            for (final MapEntry(:key, value: plate) in plates.entries) {
              if (key != id) {
                expect(_touch(plate, card), isFalse, reason: 'next card, $at');
                continue;
              }
              expect(
                _within(plate, card).top,
                greaterThan(0.95 * card.size.height),
                reason: 'over the face, $at',
              );
            }
          }
        }
        await tester.pumpWidget(const SizedBox());
      }
    }
  });

  testWidgets('as its card moves on HANGED goes with it, in its place on the '
      'card and off its name and its role, and the rays are gone', (
    tester,
  ) async {
    for (final screen in const [
      Size(320, 454),
      Size(360, 560),
      Size(375, 553),
      Size(411, 915),
    ]) {
      for (final MapEntry(key: name, value: results) in _endings.entries) {
        final r = (await _pump(
          tester,
          '',
          results: results(),
          screen: screen,
        ))!.reveal!;
        for (final RevealSpan(card: id!) in r.all(RevealBeat.stamp)) {
          final off = r.of(RevealBeat.unstamp, card: id)!;
          await _to(tester, off.start);
          Rect lies() => _within(
            _boxOf(tester, _plateOf(id)),
            _boxOf(tester, _turning(tester, id)),
          );
          final held = lies();
          const step = Duration(milliseconds: 10);
          for (var t = off.start + step; t < off.end; t += step) {
            await _to(tester, t);
            final at = '$name at $screen, ${t.inMilliseconds} ms';
            final now = lies();
            expect(
              (now.topLeft - held.topLeft).distance,
              lessThan(1),
              reason: at,
            );
            expect(
              (now.bottomRight - held.bottomRight).distance,
              lessThan(1),
              reason: at,
            );
            final words = find.descendant(
              of: _turning(tester, id),
              matching: find.byType(RichText),
            );
            for (final e in words.evaluate().where(_painted)) {
              expect(
                _touch(
                  _boxOf(tester, _plateOf(id)),
                  e.renderObject! as RenderBox,
                ),
                isFalse,
                reason: at,
              );
            }
            final rays = find.byWidgetPredicate(
              (w) => w is CustomPaint && w.painter is StampBurst,
            );
            expect(rays.evaluate().where(_painted), isEmpty, reason: at);
          }
        }
        await tester.pumpWidget(const SizedBox());
      }
    }
  });

  testWidgets('HANGED\'s rays are the whole fan in the window or none, behind '
      'every card, and gone as any card moves on', (tester) async {
    final drawn = <Size>{};
    for (final screen in _sizes) {
      for (final MapEntry(key: name, value: results) in _endings.entries) {
        final r = (await _pump(
          tester,
          '',
          results: results(),
          screen: screen,
        ))!.reveal!;
        final last = r.all(RevealBeat.stamp).lastOrNull;
        if (last != null) {
          final reason = '$name at $screen';
          await _to(tester, last.end);
          final window = tester.getRect(find.byType(EndBoardWindow));
          final fans = find.byType(RevealRays);
          for (final fan in fans.evaluate()) {
            expect(
              _painted(
                find
                    .descendant(
                      of: find.byWidget(fan.widget),
                      matching: find.byType(CustomPaint),
                    )
                    .evaluate()
                    .single,
              ),
              isTrue,
              reason: reason,
            );
            final e = find
                .descendant(
                  of: find.byWidget(fan.widget),
                  matching: find.byType(CustomPaint),
                )
                .evaluate()
                .single;
            final box = e.renderObject! as RenderBox;
            final lines =
                ((e.widget as CustomPaint).painter! as StampBurst).lines;
            expect(lines, hasLength(StampBurst.count), reason: reason);
            for (final (a, b) in lines) {
              for (final p in [a, b]) {
                expect(
                  window.contains(box.localToGlobal(p)),
                  isTrue,
                  reason: reason,
                );
              }
            }
          }
          if (fans.evaluate().isNotEmpty) {
            drawn.add(screen);
            // In the order they are painted: the rays, then every card.
            final order = [
              for (final e
                  in find
                      .byWidgetPredicate(
                        (w) => w is RevealRays || w is EndCardView,
                      )
                      .evaluate())
                e.widget is RevealRays,
            ];
            expect(order.lastIndexOf(true), lessThan(order.indexOf(false)));
          }
          final moved = r.of(RevealBeat.aside) ?? r.of(RevealBeat.drop)!;
          await _to(tester, moved.start + _frame);
          expect(
            find
                .byWidgetPredicate(
                  (w) => w is CustomPaint && w.painter is StampBurst,
                )
                .evaluate()
                .where(_painted),
            isEmpty,
            reason: reason,
          );
        }
        await tester.pumpWidget(const SizedBox());
      }
    }
    expect(drawn, contains(const Size(411, 915)));
  });

  testWidgets('a card up big stands in front of the page, its name whole on '
      'the screen and never under the banner, the roof or Play again', (
    tester,
  ) async {
    for (final screen in _sizes) {
      for (final MapEntry(key: name, value: results) in _endings.entries) {
        final r = (await _pump(
          tester,
          '',
          results: results(),
          screen: screen,
        ))!.reveal!;
        final play = tester.getRect(find.byType(PrimaryButton)).top;
        final banner = tester.getRect(find.byType(BannerSlice)).bottom;
        if (r.anyHanged) {
          final order = [
            for (final e
                in find
                    .byWidgetPredicate(
                      (w) =>
                          w is RevealStage ||
                          w is BoardRoof ||
                          w is PrimaryButton,
                    )
                    .evaluate())
              e.widget is RevealStage,
          ];
          expect(order.last, isTrue);
          expect(order.where((stage) => stage), hasLength(1));
        }
        for (var t = Duration.zero; t < r.total; t += _frame) {
          await _to(tester, t);
          final at = '$name at $screen, ${t.inMilliseconds} ms';
          // Where the board scrolls a card may come from under the foot.
          for (final e
              in find
                  .descendant(
                    of: find.byType(RevealStage),
                    matching: find.byType(ClipRect),
                  )
                  .evaluate()) {
            final clip = (e.widget as ClipRect).clipper;
            final box = e.renderObject! as RenderBox;
            if (clip == null) continue;
            expect(
              box.localToGlobal(clip.getClip(box.size).bottomLeft).dy,
              lessThan(play + 0.5),
              reason: at,
            );
          }
          for (final id in r.dead) {
            final slot = find.byWidgetPredicate(
              (w) => w is EndCardView && w.card.id == id,
            );
            final up = _driver(tester)!.isUp(id);
            expect(
              _seen(
                    find.descendant(
                      of: slot,
                      matching: find.byType(BoardCardBack),
                    ),
                  ) +
                  _seen(
                    find.descendant(of: slot, matching: find.byType(BoardCard)),
                  ),
              up ? 0 : 1,
              reason: 'one card, $at',
            );
            if (!up) continue;
            final lift = r.of(RevealBeat.lift, card: id)!;
            final drop = r.of(RevealBeat.drop, card: id)!;
            if (t < lift.end || t > drop.start) continue;
            final turn = r.turnOf(id).at(t);
            final card = _twinRect(tester, id);
            expect(card.bottom, lessThan(play), reason: at);
            expect(card.left, greaterThan(0), reason: at);
            expect(card.right, lessThan(screen.width), reason: at);
            if (turn > 0 && turn < 1) continue;
            expect(card.top, greaterThan(banner), reason: at);
          }
        }
        await tester.pumpWidget(const SizedBox());
      }
    }
  });

  testWidgets('no part of a card up is see-through: it is there or it is not', (
    tester,
  ) async {
    for (final MapEntry(key: name, value: results) in _endings.entries) {
      final r = (await _pump(tester, '', results: results()))!.reveal!;
      for (var t = Duration.zero; t < r.total; t += _frame) {
        await _to(tester, t);
        for (final e in find.byType(RevealHanged).evaluate()) {
          final paints = find.descendant(
            of: find.byWidget(e.widget),
            matching: find.byType(RevealPaint),
          );
          for (final p in paints.evaluate()) {
            expect(
              (p.widget as RevealPaint).opacity?.call() ?? 1,
              anyOf(0, 1),
              reason: '$name at ${t.inMilliseconds} ms',
            );
          }
        }
      }
      await tester.pumpWidget(const SizedBox());
    }
  });

  for (final still in [false, true]) {
    testWidgets(
      'the Hunter\'s twine is there from the lift of the friend taken '
      'until the board\'s own takes over${still ? ', motion off' : ''}',
      (tester) async {
        final r = (await _pump(
          tester,
          'results',
          reduceMotion: still,
        ))!.reveal!;
        final taken = r.dead.last;
        final lift = r.of(RevealBeat.lift, card: taken)!;
        final drop = r.of(RevealBeat.drop, card: taken)!;
        final driver = _driver(tester)!;
        for (var t = Duration.zero; t < r.total; t += _frame) {
          await _to(tester, t);
          final now = driver.now, at = '${t.inMilliseconds} ms';
          final own = _seen(
            find.descendant(
              of: find.byType(HunterTwine),
              matching: find.byType(Twine),
            ),
          );
          expect(own, now < drop.end ? 0 : 1, reason: at);
          final tie = driver.at(RevealBeat.tie, card: taken);
          if (now <= lift.start) expect(tie, 0, reason: at);
          if (now >= lift.end) expect(tie, 1, reason: at);
        }
        expect(find.byType(RevealTie), findsOneWidget);
      },
    );
  }

  testWidgets('a phone that slept through the reveal\'s beats: one knock in a '
      'frame at most, and none for a beat long past', (tester) async {
    var r = (await _pump(tester, 'results_tie'))!.reveal!;
    await _to(tester, r.knocks.last);
    expect(_buzzes, hasLength(1), reason: 'both beats in one frame');
    await tester.pumpWidget(const SizedBox());
    r = (await _pump(tester, 'results_tie'))!.reveal!;
    await _to(tester, r.knocks.last + Motion.settle);
    expect(_buzzes, isEmpty);
    await pressAtLikeAFinger(tester, const Offset(195, 400));
    await tester.pump(const Duration(seconds: 3));
    expect(_buzzes, isEmpty);
  });

  testWidgets('a mouse wheel settles the board as a touch does', (
    tester,
  ) async {
    await _pump(tester, '', results: endTen(), screen: const Size(360, 560));
    await _to(tester, const Duration(milliseconds: 600));
    expect(_driver(tester), isNotNull, reason: 'opening there is no scroll');
    final mouse = TestPointer(1, PointerDeviceKind.mouse)
      ..hover(tester.getCenter(find.byType(EndBoardWindow)));
    await tester.sendEventToBinding(mouse.scroll(const Offset(0, 30)));
    await tester.pump();
    await tester.pump();
    expect(_driver(tester), isNull);
  });

  testWidgets('motion off: the same news at the same moments in still '
      'pictures, nothing moving between them', (tester) async {
    for (final MapEntry(key: name, value: results) in _endings.entries) {
      await _pump(tester, '', results: results(), reduceMotion: true);
      final driver = _driver(tester)!;
      final r = driver.reveal!;
      final seen = <Duration>{};
      for (var t = Duration.zero; t < r.total; t += _frame) {
        await _to(tester, t);
        seen.add(driver.now);
        // Nothing half way: whatever has begun is over, but for the rows
        // still to turn.
        for (final span in r.spans) {
          expect(
            span.at(driver.now),
            anyOf(0, 1),
            reason: '$name at ${t.inMilliseconds} ms: ${span.kind.name}',
          );
        }
        expect(
          _buzzes,
          hasLength(r.knocks.where((k) => k <= driver.played).length),
          reason: '$name at ${t.inMilliseconds} ms',
        );
      }
      expect(seen, hasLength(r.stills.length), reason: name);
      await tester.pump(_frame * 2);
      expect(_driver(tester), isNull);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('motion switched off on the phone itself: the pictures keep '
      'their time', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await _pump(tester, 'results_moved_dead_card', reduceMotion: true);
    final r = _driver(tester)!.reveal!;
    await tester.pump(r.knocks.single - _frame);
    expect(_driver(tester)!.now, Duration.zero);
    expect(_buzzes, isEmpty);
    await tester.pump(_frame);
    expect(_seen(_stamp), 1);
    expect(_buzzes, [_thud]);
    await tester.pump(r.total - r.knocks.single - _frame);
    expect(_driver(tester), isNotNull);
  });

  testWidgets('a screen reader: the settled board at frame one, faded in, and '
      'the one knock', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(accessibleNavigation: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await _pump(tester, 'results_moved_dead_card');
    expect(_driver(tester), isNull);
    expect(_backs, findsNothing);
    await tester.pump();
    expect(_buzzes, [_thud]);
    await tester.pumpAndSettle();
    expect(_buzzes, hasLength(1));
  });

  testWidgets('opened late (no reveal): settled, nothing moves or vibrates', (
    tester,
  ) async {
    await _pump(tester, 'results_moved_dead_card', reveal: false);
    expect(_driver(tester), isNull);
    expect(_backs, findsNothing);
    await tester.pumpAndSettle();
    expect(_buzzes, isEmpty);
  });

  testWidgets('nobody hanged: nothing lifts or is stamped; the light knock as '
      'the banner unrolls', (tester) async {
    final r = (await _pump(tester, 'results_nobody_dies'))!.reveal!;
    expect(find.byType(RevealHanged), findsNothing);
    for (
      var t = Duration.zero;
      t < r.total;
      t += const Duration(milliseconds: 50)
    ) {
      await _to(tester, t);
      expect(_seen(_stamp), 0);
      if (t < r.knocks.single) expect(_buzzes, isEmpty);
    }
    await _to(tester, r.total);
    await tester.pump(_frame);
    expect(_buzzes, [_light]);
  });

  testWidgets('the banner is furled at the start and unrolls once: nothing of '
      'it at the start, all of it once its beat is over', (tester) async {
    final r = (await _pump(tester, 'results_moved_dead_card'))!.reveal!;
    expect(_bannerOpen(tester), 0);
    await _to(tester, r.of(RevealBeat.banner)!.start);
    expect(_bannerOpen(tester), 0);
    await _to(tester, r.of(RevealBeat.banner)!.end);
    expect(_bannerOpen(tester), closeTo(1, 0.01));
  });

  testWidgets('ten players on a short phone: the board stands where it opens '
      'from frame one, and settles there', (tester) async {
    _buzzes = [];
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pumpEndBoardOn(
      tester,
      widened(
        recordedResults('results_doppelganger'),
        add: 2,
        rename: longEndNames,
      ),
      reveal: true,
    );
    final r = _driver(tester)!.reveal!;
    final scrollable = find.byType(Scrollable);
    double offset() =>
        tester.state<ScrollableState>(scrollable).position.pixels;
    expect(r.scroll, greaterThan(0));
    expect(offset(), closeTo(r.scroll, 0.5));
    await _to(tester, r.of(RevealBeat.lift)!.start);
    expect(offset(), closeTo(r.scroll, 0.5));
    await pressAtLikeAFinger(tester, const Offset(180, 300));
    await tester.pump();
    expect(offset(), closeTo(r.scroll, 0.5), reason: 'settled where it opens');
  });

  testWidgets('a new payload on the same phone is planned again: the board '
      'shows the new players, not a stale plan', (tester) async {
    int you() => tester
        .widgetList<EndCardView>(find.byType(EndCardView))
        .singleWhere((v) => v.card.you)
        .card
        .id;
    await _pump(tester, 'results_moved_dead_card', reveal: false);
    final first = GameOutcome.fromJson(
      recordedResults('results_moved_dead_card'),
    );
    expect(you(), first.seats.first.id);
    // The same board seen by another player: the seal moves.
    await pumpEndBoardOn(
      tester,
      recordedResults('results_moved_dead_card'),
      viewer: 1,
      host: false,
    );
    expect(find.byType(EndBoardView), findsOneWidget);
    expect(you(), first.seats[1].id);
    // Another game's results: its own players.
    final next = recordedResults('results_nobody_dies');
    await pumpEndBoardOn(tester, next, viewer: 2);
    final names = {
      for (final v in tester.widgetList<EndCardView>(find.byType(EndCardView)))
        v.card.name,
    };
    expect(names, {for (final s in GameOutcome.fromJson(next).seats) s.name});
    expect(you(), GameOutcome.fromJson(next).seats[2].id);
  });

  testWidgets('a board planned again mid-reveal and then removed in the same '
      'frame settles nothing after it is gone', (tester) async {
    await _pump(tester, 'results_moved_dead_card');
    await tester.pump(const Duration(milliseconds: 200));
    // A turned phone plans the board again: it settles after the frame ...
    tester.view.physicalSize = const Size(360, 780);
    await tester.pump();
    // ... but the board is already gone by then.
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('while the reveal runs, the paper that holds still is painted '
      'once: the sky, the roof, the frame, the lantern and the foot', (
    tester,
  ) async {
    final painted = <RenderObject, int>{};
    debugOnProfilePaint = (o) =>
        painted.update(o, (n) => n + 1, ifAbsent: () => 1);
    final r = (await _pump(tester, 'results_moved_dead_card'))!.reveal!;
    await tester.pump(const Duration(milliseconds: 17));
    List<RenderObject> under(Type type) => [
      for (final e in find.byType(type).evaluate())
        for (final d
            in find
                .descendant(
                  of: find.byWidget(e.widget),
                  matching: find.byWidgetPredicate((_) => true),
                )
                .evaluate())
          if (d.renderObject != null) d.renderObject!,
    ];
    final still = {
      for (final type in [
        LayeredArt,
        BoardRoof,
        BoardFrame,
        EndLantern,
        PrimaryButton,
      ])
        type: under(type),
    };
    for (final MapEntry(key: type, value: objects) in still.entries) {
      expect(objects, isNotEmpty, reason: '$type is on the board');
    }
    final before = {
      for (final o in still.values.expand((x) => x)) o: painted[o] ?? 0,
    };
    var frames = 0;
    // Every beat: the lift, the stamp, the banner, the drop, the rows, the
    // tags, a frame each 17 ms.
    for (
      var t = const Duration(milliseconds: 34);
      t < r.total;
      t += const Duration(milliseconds: 17)
    ) {
      await _to(tester, t);
      frames++;
    }
    final again = [
      for (final MapEntry(key: type, value: objects) in still.entries)
        for (final o in objects)
          if ((painted[o] ?? 0) != before[o]) '$type: $o',
    ];
    debugOnProfilePaint = null;
    expect(frames, greaterThan(80));
    expect(again, isEmpty, reason: 'repainted during the reveal');
  });

  testWidgets('a frame of the reveal builds nothing and lays nothing out, from '
      'its first to its last', (tester) async {
    for (final MapEntry(key: name, value: results) in _endings.entries) {
      final r = (await _pump(tester, '', results: results()))!.reveal!;
      final work = <String>[];
      debugOnRebuildDirtyWidget = (e, _) => work.add('built ${e.widget}');
      debugPrintLayouts = true;
      final print = debugPrint;
      debugPrint = (line, {wrapWidth}) => work.add('$line');
      for (var t = _frame; t < r.total; t += _frame) {
        await _to(tester, t);
        if (work.isNotEmpty) break;
      }
      debugOnRebuildDirtyWidget = null;
      debugPrintLayouts = false;
      debugPrint = print;
      expect(work, isEmpty, reason: name);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('settled, the reveal is the static board, pixel for pixel', (
    tester,
  ) async {
    Future<List<int>> picture({required bool reveal}) async {
      await _pump(tester, 'results_moved_dead_card', reveal: reveal);
      final images = [
        for (final e in find.byType(Image).evaluate())
          ((e.widget as Image).image, e),
      ];
      await tester.runAsync(
        () => Future.wait([for (final (p, e) in images) precacheImage(p, e)]),
      );
      if (reveal) await tester.pump(const Duration(seconds: 3));
      await tester.pump();
      expect(_driver(tester), isNull);
      final bytes = await tester.runAsync(() async {
        final image = await captureImage(tester.binding.rootElement!);
        final data = await image.toByteData();
        image.dispose();
        return data!.buffer.asUint8List().toList();
      });
      await tester.pumpWidget(const SizedBox());
      return bytes!;
    }

    final settled = await picture(reveal: true);
    final still = await picture(reveal: false);
    expect(settled.length, still.length);
    expect(settled, still);
  });
}
