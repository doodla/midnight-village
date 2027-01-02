import 'dart:io';
import 'dart:math' as math;

import '../../../helpers/finger.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/feel/card_flight.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/night/night_board.dart';
import 'package:midnight_village/design_system/night/own_night_card.dart';
import 'package:midnight_village/design_system/primitives/art_picture.dart';
import 'package:midnight_village/design_system/primitives/card_back_paper.dart';
import 'package:midnight_village/design_system/primitives/face_down_card.dart';
import 'package:midnight_village/design_system/primitives/hold_to_reveal.dart';
import 'package:midnight_village/design_system/primitives/paper_flip.dart';
import 'package:midnight_village/design_system/primitives/player_token.dart';
import 'package:midnight_village/design_system/primitives/text_backing.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/presentation/shell/your_card_screen.dart';
import 'package:midnight_village/features/lobby/presentation/deck_screen.dart'
    show minSeats;

import '../../../helpers/component_sheet.dart' show holdDown;
import '../../../helpers/screen_sweep.dart' show sweepScales, sweepSizes;
import '../../../helpers/sheet/sheet_data.dart' as sheet;
import '../../../helpers/shell_setup.dart';

/// 04 to the night board through the real shell: the player's own card is
/// carried from 04 to "You" (`CardFlight`), one card in every frame, from
/// 04's rect to the board's on [Motion.curve] by the frame clock, the board
/// taking touches all the while; with reduce motion it is simply there.

/// One table: [seats] at it (game 7's five, with seats left or added), at a
/// phone's [size] and text [scale].
typedef _Case = ({int seats, Size size, double scale});

/// Every table the server seats, from the fewest to the catalogue's largest
/// (game 8's nine and one more), each at one of the sweep's phones and text
/// sizes in turn, so every phone and every text size is flown.
final _cases = <_Case>[
  for (var seats = minSeats; seats <= sheet.nineSeats.length + 1; seats++)
    (
      seats: seats,
      size: sweepSizes[seats % sweepSizes.length],
      scale: sweepScales[seats % sweepScales.length],
    ),
];

/// [me] at a table of [seats], from game 7's five.
Map<String, dynamic> _at(Map<String, dynamic> me, int seats) => sheet.tableOf(
  me,
  leave: {sheet.esme.name, sheet.dev.name}.take(5 - seats.clamp(0, 5)).toSet(),
  add: seats > 5 ? seats - 5 : 0,
);

/// Gaps between frames, uneven, with dropped frames among them (a busy
/// phone), long enough together to see the flight land.
const _gaps = [16, 16, 48, 7, 120, 16, 33, 90, 16, 16, 200, 16, 16];

Finder get _flying => find.byKey(CardFlight.flyingKey);
Finder get _onCard => find.descendant(
  of: find.byType(YourCardScreen),
  matching: find.byType(CardFlightPicture),
);
Finder get _onBoard => find.descendant(
  of: find.byKey(OwnNightCard.boardKey),
  matching: find.byType(CardFlightPicture),
);

/// Whether [box] is drawn: every box above it paints it (a hidden card, a
/// screen at no opacity, do not).
bool _painted(RenderObject box) {
  RenderObject child = box;
  for (var parent = box.parent; parent != null; parent = parent.parent) {
    if (!parent.paintsChild(child)) return false;
    child = parent;
  }
  return true;
}

/// Every own card back drawn in this frame, by the part that draws it.
List<String> _ownBacks(WidgetTester tester) => [
  for (final (name, finder) in [
    ('the flying card', _flying),
    ('04\'s card', _onCard),
    ('the board\'s "You"', _onBoard),
  ])
    for (final element
        in find
            .descendant(of: finder, matching: find.byType(CardBackPaper))
            .evaluate())
      if (_painted(element.renderObject!)) name,
];

/// Whether [box] is drawn, as [_painted], but for the fades over it: the
/// board fades in, and what is on it with it.
bool _drawn(RenderObject box) {
  RenderObject child = box;
  for (var parent = box.parent; parent != null; parent = parent.parent) {
    if (parent is! RenderOpacity &&
        parent is! RenderAnimatedOpacity &&
        !parent.paintsChild(child)) {
      return false;
    }
    child = parent;
  }
  return true;
}

/// The board's "You": its token and its tag are each painted once in every
/// frame from the board's first (the card lands under its token, which is not
/// moved by it).
void _youShown(WidgetTester tester, String when) {
  for (final (what, type) in [
    ('token', PlayerToken),
    ('"You" tag', TextBacking),
  ]) {
    final all = find.descendant(
      of: find.byKey(OwnNightCard.boardKey),
      matching: find.byType(type),
    );
    final painted = [
      for (final element in all.evaluate())
        if (_drawn(element.renderObject!)) element,
    ];
    expect(painted, hasLength(1), reason: '$when: the $what, once');
    final drawn = _onScreen(painted.single);
    for (final element in all.evaluate()) {
      _near(drawn, _onScreen(element), '$when: the $what, where it lies');
    }
  }
}

/// Where [name] is declared in `card_flight.dart`, as `file:line`.
String _declared(String name) {
  const file = 'lib/design_system/feel/card_flight.dart';
  final lines = File(file).readAsLinesSync();
  final at = lines.indexWhere((l) => l.startsWith('class $name '));
  return 'frontend/$file:${at + 1}';
}

/// How many faces are drawn in this frame, the right way up.
int _facesUp(WidgetTester tester) => find
    .byType(HeldFace)
    .evaluate()
    .where((e) => _painted(e.renderObject!))
    .length;

/// 04 paints no face and no role art from the frame its card takes off, the
/// finger let go [release] into the flight; one own card is drawn, and the
/// face is nowhere in the tree, painted or not.
void _faceAway(WidgetTester tester, Duration release, Duration elapsed) {
  Iterable<Element> on04(Type type) => find
      .descendant(of: find.byType(YourCardScreen), matching: find.byType(type))
      .evaluate()
      .where((e) => _painted(e.renderObject!));
  final shown = [
    for (final _ in on04(HeldFace)) 'a HeldFace',
    for (final e in on04(ArtPicture))
      if ((e.widget as ArtPicture).image.path.contains('roles/'))
        'the role art ${(e.widget as ArtPicture).image.path}',
  ];
  final when =
      'let go ${release.inMilliseconds} ms into the flight, at '
      '${elapsed.inMilliseconds} ms';
  expect(
    shown,
    isEmpty,
    reason:
        '${_declared('CardFlightFrom')}: $when 04 paints '
        '$shown while its back flies to the board: two own cards, one face up. '
        'Fix: CardFlightFrom keeps all of its child hidden from a take-off '
        'until it is disposed.',
  );
  expect(
    find.byType(HeldFace, skipOffstage: false),
    findsNothing,
    reason: '$when: the face closed in the frame its screen began to go',
  );
  expect(
    _ownBacks(tester),
    hasLength(1),
    reason: '$when: one own card back in a frame',
  );
}

/// Where `drawnRect` is declared, as `file:line`.
String get _drawnRect {
  const file = 'lib/design_system/feel/card_flight_boxes.dart';
  final lines = File(file).readAsLinesSync();
  final at = lines.indexWhere((l) => l.contains('Rect get drawnRect'));
  return 'frontend/$file:${at + 1}';
}

/// The flying back has a card's own shape: between the shape of 04's card
/// as laid out ([from]) and the board's, where it lands (the flying back is
/// laid out at that size), never squashed by how 04's card is drawn.
void _cardShaped(WidgetTester tester, Size from, String when) {
  final rect = tester.getRect(_flying);
  final to = tester.getSize(_flying);
  final shapes = [from.width / from.height, to.width / to.height];
  final (wide, narrow) = (shapes.reduce(math.max), shapes.reduce(math.min));
  final (least, most) = (rect.width / wide, rect.width / narrow);
  expect(
    rect.height,
    inInclusiveRange(least - 0.5, most + 0.5),
    reason:
        '$_drawnRect: $when the flying back is drawn ${rect.size}, not the '
        'shape of 04\'s card $from or of the board\'s $to: it is squashed. '
        'Fix: _PictureBox.drawnRect gives a flight\'s ends the picture\'s '
        'own shape, centred where it is drawn, scaled by the larger of drawn '
        'to laid-out width and height.',
  );
}

Rect _onScreen(Element element) {
  final box = element.renderObject! as RenderBox;
  return MatrixUtils.transformRect(
    box.getTransformTo(null),
    Offset.zero & box.size,
  );
}

/// Starts at 04 for [c] and lets the night open: returns 04's card rect and
/// how many faces were up in the last frame before the board, and the shell,
/// at the frame the board is first drawn.
Future<(Rect, int, ShellSetup)> _open(
  WidgetTester tester,
  _Case c, {
  bool disableAnimations = false,
  Future<void> Function()? before,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = c.size;
  addTearDown(tester.view.reset);
  final s = await ShellSetup.pump(
    tester,
    _at(sheet.recordedMe('me_look_ready'), c.seats),
    learned: const {Cue.hold},
    textScale: c.scale,
    disableAnimations: disableAnimations,
  );
  await s.settle(tester);
  await before?.call();
  s.answerMe(_at(sheet.recordedMe('me_choose_prompt_seer'), c.seats));
  s.resume();
  var last = tester.getRect(_onCard);
  var up = _facesUp(tester);
  for (var i = 0; i < 40 && find.byType(NightBoard).evaluate().isEmpty; i++) {
    last = tester.getRect(_onCard);
    up = _facesUp(tester);
    await tester.pump(const Duration(milliseconds: 5));
  }
  expect(find.byType(NightBoard), findsOneWidget);
  return (last, up, s);
}

void _near(Rect drawn, Rect expected, String what) {
  for (final (side, a, b) in [
    ('left', drawn.left, expected.left),
    ('top', drawn.top, expected.top),
    ('right', drawn.right, expected.right),
    ('bottom', drawn.bottom, expected.bottom),
  ]) {
    expect(
      (a - b).abs(),
      lessThan(0.5),
      reason: '$what: its $side is at $a, not $b (drawn $drawn, $expected)',
    );
  }
}

void main() {
  group('04 to the night board, the own card carried', () {
    for (final c in _cases) {
      testWidgets('${c.seats} seats at ${c.size.width}x${c.size.height}, '
          'text x${c.scale}: one card, from 04\'s rect to "You" by the clock', (
        tester,
      ) async {
        final (from, _, s) = await _open(tester, c);
        expect(_ownBacks(tester), [
          'the flying card',
        ], reason: 'the frame the board opens');
        _youShown(tester, 'the frame the board opens');
        // Where "You" is drawn, frame by frame (its first board's wave lifts
        // it a moment later): the flight lands on it, wherever it is.
        var to = tester.getRect(_onBoard);
        _near(
          tester.getRect(_flying),
          from,
          'the take-off frame (it starts where 04\'s card was last drawn)',
        );
        // Its clock starts once the take-off frame is drawn.
        var elapsed = 0;
        var left = (to.center - from.center).distance;
        for (final (i, gap) in _gaps.indexed) {
          await tester.pump(Duration(milliseconds: gap));
          if (i > 0) elapsed += gap;
          to = tester.getRect(_onBoard);
          final drawn = _ownBacks(tester);
          expect(
            drawn,
            hasLength(1),
            reason:
                'at $elapsed ms $drawn are drawn: one own card in a frame, '
                'so the ends of a flight are not painted while it flies '
                '(CardFlight hides them)',
          );
          _youShown(tester, 'at $elapsed ms');
          if (_flying.evaluate().isEmpty) {
            expect(drawn, ['the board\'s "You"'], reason: 'landed');
            break;
          }
          final share = Motion.curve.transform(
            (elapsed / Motion.carry.inMilliseconds).clamp(0.0, 1.0),
          );
          final rect = tester.getRect(_flying);
          _near(rect, Rect.lerp(from, to, share)!, 'at $elapsed ms');
          final now = (to.center - rect.center).distance;
          expect(now, lessThanOrEqualTo(left + 0.01), reason: 'backwards');
          left = now;
          if (share == 1) _near(rect, to, 'the last flight frame');
        }
        expect(_flying, findsNothing, reason: 'it lands');
        await s.close(tester);
      });
    }

    final first = _cases.first;
    for (
      var release = Duration.zero;
      release <= Motion.carry;
      release += fingerFrame
    ) {
      testWidgets(
        'a face held up on 04 is put away: the flight carries a back, '
        'let go ${release.inMilliseconds} ms into it',
        (tester) async {
          final fingers = <TestGesture>[];
          final (_, up, s) = await _open(
            tester,
            first,
            before: () async =>
                fingers.add(await holdDown(tester, find.byType(FaceDownCard))),
          );
          expect(up, 1, reason: 'the face was up as the night came');
          _faceAway(tester, release, Duration.zero);
          var elapsed = Duration.zero;
          Future<void> frame() async {
            await tester.pump(fingerFrame);
            elapsed += fingerFrame;
            _faceAway(tester, release, elapsed);
          }

          while (elapsed < release) {
            await frame();
          }
          await fingers.single.up();
          while (elapsed < Motion.carry * 2) {
            await frame();
          }
          expect(_ownBacks(tester), ['the board\'s "You"']);
          await s.close(tester);
        },
      );
    }

    /// The night opens [at] into 04's card turning: up ([lift] false, the
    /// finger down) or back down ([lift], the face let go).
    Future<void> openMidTurn(
      WidgetTester tester,
      Duration at, {
      required bool lift,
    }) async {
      TestGesture? finger;
      var from = Size.zero;
      final (_, _, s) = await _open(
        tester,
        first,
        before: () async {
          from = tester.getSize(_onCard);
          final card = find.byType(FaceDownCard);
          if (lift) {
            finger = await holdDown(tester, card);
            await finger!.up();
            await tester.pump();
          } else {
            finger = await tester.startGesture(tester.getCenter(card.first));
            await tester.pump(HoldToReveal.holdDelay);
          }
          await tester.pump(at);
        },
      );
      final when = lift ? 'turning back' : 'turning up';
      var elapsed = Duration.zero;
      while (_flying.evaluate().isNotEmpty) {
        final now =
            '$when ${at.inMilliseconds} ms, ${elapsed.inMilliseconds} '
            'ms into the flight:';
        _cardShaped(tester, from, now);
        _faceAway(tester, Duration.zero, elapsed);
        await tester.pump(fingerFrame);
        elapsed += fingerFrame;
      }
      expect(elapsed, greaterThan(Duration.zero), reason: '$when: it flew');
      if (!lift) await finger!.up();
      await tester.pump(fingerFrame);
      expect(_ownBacks(tester), ['the board\'s "You"']);
      await s.close(tester);
    }

    for (final (lift, turn) in [
      (false, HoldToReveal.flip),
      (true, PaperFlip.turnBack),
    ]) {
      for (var at = Duration.zero; at <= turn; at += fingerFrame) {
        testWidgets(
          'the night opens ${at.inMilliseconds} ms into 04\'s card turning '
          '${lift ? 'back' : 'up'}: the flying back keeps the card\'s shape',
          (tester) => openMidTurn(tester, at, lift: lift),
        );
      }
    }

    testWidgets('the board, whole, takes a press during the flight, and a '
        'finger on "You" lands it at once', (tester) async {
      final (_, _, s) = await _open(tester, first);
      await tester.pump(fingerFrame);
      await tester.pump(Motion.turnWakes);
      expect(_flying, findsOneWidget);
      final seat = find.ancestor(
        of: find.text(sheet.ben.name).last,
        matching: find.byType(FaceDownCard),
      );
      await pressLikeAFinger(tester, seat);
      expect(tester.widget<FaceDownCard>(seat).selected, isTrue);
      expect(
        _flying,
        findsOneWidget,
        reason: 'a press elsewhere lands nothing',
      );
      await pressLikeAFinger(tester, find.byKey(OwnNightCard.boardKey));
      expect(_flying, findsNothing);
      expect(_ownBacks(tester), ['the board\'s "You"']);
      await s.close(tester);
    });

    testWidgets('with reduce motion the card is simply in its place', (
      tester,
    ) async {
      final (_, _, s) = await _open(tester, first, disableAnimations: true);
      expect(_flying, findsNothing);
      expect(_ownBacks(tester), ['the board\'s "You"']);
      await tester.pump(const Duration(milliseconds: 16));
      expect(_flying, findsNothing);
      await s.close(tester);
    });
  });
}
