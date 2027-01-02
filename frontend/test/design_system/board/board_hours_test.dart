// How each hour comes to the painted board, frame by frame: when the moon
// moves, when the light begins, how long it takes, and what is drawn for it.

import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/board/board_ground.dart';
import 'package:midnight_village/design_system/board/board_light.dart';
import 'package:midnight_village/design_system/board/board_hour.dart';
import 'package:midnight_village/design_system/board/board_places.dart';
import 'package:midnight_village/design_system/primitives/asked_again.dart';

import '../../helpers/pump_skinned.dart';
import 'bold_harness.dart' show HeardBundle;

const _ms = Duration(milliseconds: 1);

/// Holds one hour's pictures back until [open].
class _Gate extends HeardBundle {
  _Gate(this.hour);

  final BoardHour hour;
  final open = Completer<void>();

  @override
  Future<ByteData> load(String key) async {
    if (key.contains('/board/') && key.contains(hour.name)) {
      await open.future;
    }
    return super.load(key);
  }
}

class _Board {
  _Board(this.tester, {this.still = false, HeardBundle? pictures})
    : pictures = pictures ?? HeardBundle();

  final HeardBundle pictures;

  final WidgetTester tester;
  final bool still;
  final told = <BoardHour>[];

  Future<void> show(BoardHour hour) => pumpSkinned(
    tester,
    Builder(
      builder: (context) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: still),
        child: DefaultAssetBundle(
          bundle: pictures,
          child: BoardGround(
            places: BoardPlaces(size: const Size(411, 915), friends: 10),
            hour: hour,
            onStill: told.add,
          ),
        ),
      ),
    ),
  );

  /// Lets the pictures come in, no time passing on the board.
  Future<void> read() async {
    for (var i = 0; i < 12; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 40)),
      );
      await tester.pump();
    }
  }

  Future<void> rest() async {
    for (var round = 0; round < 3; round++) {
      await read();
      for (var i = 0; i < 40; i++) {
        await tester.pump(_ms * 100);
      }
    }
  }

  /// On the board, everything still, in the light of [hour], as an evening
  /// comes to it.
  Future<void> standsAt(BoardHour hour) async {
    await show(BoardHour.dusk);
    await rest();
    for (final next in BoardHour.values.skip(1).take(hour.index)) {
      await show(next);
      await rest();
    }
    expect(told.last, hour);
  }

  bool get seen => find.byType(BoardLight).evaluate().isNotEmpty;

  BoardLight get _light => tester.widget(find.byType(BoardLight));

  /// How far the coming light has come; null: there is one light only.
  double? get light => _light.coming == null ? null : _light.change.value;

  /// The moon's painter: from which hour to which, and how far.
  MoonWay get _moon => tester
      .widgetList<CustomPaint>(find.byType(CustomPaint))
      .map((paint) => paint.painter)
      .whereType<MoonWay>()
      .first;
  bool get moonMoves => _moon.way.value < 1;

  BoardHour get hour => _moon.to;

  /// The milliseconds after which [test] is first true, by tens.
  Future<int> until(bool Function() test) async {
    for (var ms = 0; ms < 3000; ms += 10) {
      if (test()) return ms;
      await tester.pump(_ms * 10);
    }
    fail('never');
  }
}

void main() {
  Future<_Board> board(
    WidgetTester tester,
    BoardHour at, {
    bool still = false,
  }) async {
    addTearDown(() async => tester.pumpWidget(const SizedBox()));
    final board = _Board(tester, still: still);
    await board.standsAt(at);
    return board;
  }

  testWidgets('the night comes as it always has: the moon for 0.9 s, then the '
      'light for 0.7 s', (tester) async {
    final evening = await board(tester, BoardHour.dusk);
    await evening.show(BoardHour.night);
    await tester.pump();
    expect(evening.moonMoves, isTrue);
    final up = await evening.until(() => !evening.moonMoves);
    expect(up, closeTo(900, 20));
    expect(evening.light, lessThan(0.05), reason: 'not before the moon is up');
    final lit = await evening.until(() => evening.light == null);
    expect(lit, closeTo(700, 40));
  });

  testWidgets('at dawn the light begins as the moon goes under', (
    tester,
  ) async {
    final evening = await board(tester, BoardHour.night);
    await evening.show(BoardHour.day);
    await tester.pump();
    final begins = await evening.until(() => evening.light! > 0.05);
    expect(begins, inInclusiveRange(500, 700));
    final lit = await evening.until(() => evening.light == null);
    expect(begins + lit, inInclusiveRange(1150, 1300));
    expect(evening.moonMoves, isFalse);
  });

  testWidgets('the red light is there at once, and no moon is waited for', (
    tester,
  ) async {
    final evening = await board(tester, BoardHour.day);
    await evening.show(BoardHour.sunset);
    await tester.pump();
    expect(evening.hour, BoardHour.sunset);
    expect(evening.moonMoves, isFalse);
    expect(evening.light, isNull, reason: 'the sunset alone');
  });

  for (final from in BoardHour.values) {
    final to = from.next;
    testWidgets('from the ${from.name} to the ${to.name} the coming board is '
        'drawn unseen first, no more than two are drawn at once, and the lamp '
        'fades with them by its own paint', (tester) async {
      final evening = await board(tester, from);
      final coming = evening._light.coming!;
      List<RawImage> drawn(ui.Image? now, ui.Image? next) => [
        for (final image in tester.widgetList<RawImage>(find.byType(RawImage)))
          if (image.image == now || image.image == next) image,
      ];
      List<PlatePainter> plates() => [
        for (final paint in tester.widgetList<CustomPaint>(
          find.byType(CustomPaint),
        ))
          if (paint.painter case final PlatePainter plate
              when plate.height == 915)
            plate,
      ];
      final unseen = plates().last;
      expect(plates(), hasLength(2));
      expect(unseen.image, same(coming.plate));
      expect(unseen.opacity!.value, inExclusiveRange(0, 0.005));

      await evening.show(to);
      while (evening.moonMoves || evening.light != null) {
        final all = plates();
        expect(all.length, lessThanOrEqualTo(2));
        if (evening._light.coming case final next?) {
          expect(next, same(coming), reason: 'what was drawn unseen');
          final [_, lamp] = drawn(evening._light.now.lamp, next.lamp);
          expect(lamp.opacity!.value, all.last.opacity!.value);
        }
        await tester.pump(_ms * 20);
        if (evening.hour != to) break;
      }
      expect(evening._light.now.lamp, same(coming.lamp));
      for (final layer in [Opacity, FadeTransition, AnimatedOpacity]) {
        expect(
          find.descendant(
            of: find.byType(BoardGround),
            matching: find.byType(layer),
          ),
          findsNothing,
        );
      }
    });
  }

  testWidgets('from the sunset to the next dusk no moon crosses the sky', (
    tester,
  ) async {
    final evening = await board(tester, BoardHour.sunset);
    await evening.show(BoardHour.dusk);
    await tester.pump();
    expect(evening.light, lessThan(0.05));
    for (var ms = 0; ms < 700; ms += 20) {
      expect(evening.moonMoves, isFalse, reason: 'at $ms ms');
      await tester.pump(_ms * 20);
    }
    await evening.rest();
    expect(evening.told.last, BoardHour.dusk);
  });

  for (final hour in [BoardHour.day, BoardHour.sunset]) {
    testWidgets('a phone that comes late finds the ${hour.name} standing: the '
        'dusk the board stood in is not seen again', (tester) async {
      final evening = await board(tester, BoardHour.dusk);
      await evening.show(hour);
      expect(evening.seen, isFalse);
      for (var i = 0; i < 200 && !evening.seen; i++) {
        await tester.runAsync(() => Future<void>.delayed(_ms * 5));
        await tester.pump();
      }
      expect(evening.hour, hour);
      expect(evening.moonMoves, isFalse);
      expect(evening.light ?? 1, 1);
      await evening.rest();
      expect(evening.told, [BoardHour.dusk, hour]);
    });

    testWidgets('and one whose board was still being read never sees another '
        'hour than the ${hour.name}', (tester) async {
      addTearDown(() async => tester.pumpWidget(const SizedBox()));
      final evening = _Board(tester);
      await evening.show(BoardHour.dusk);
      await evening.show(hour);
      for (var i = 0; i < 200 && !evening.seen; i++) {
        await tester.runAsync(() => Future<void>.delayed(_ms * 5));
        await tester.pump();
      }
      expect(evening.hour, hour);
      await evening.rest();
      expect(evening.told, [hour]);
    });
  }

  for (final hour in [BoardHour.night, BoardHour.sunset]) {
    testWidgets('the ${hour.name} taken back while it is being read does not '
        'come', (tester) async {
      addTearDown(() async => tester.pumpWidget(const SizedBox()));
      final gate = _Gate(hour);
      final evening = _Board(tester, pictures: gate);
      await evening.show(BoardHour.dusk);
      await evening.rest();
      await evening.show(hour);
      await evening.rest();
      await evening.show(BoardHour.dusk);
      await tester.pump();
      expect(evening.seen, isTrue);
      gate.open.complete();
      for (var i = 0; i < 40; i++) {
        await evening.read();
        await tester.pump(_ms * 100);
        expect(evening.hour, BoardHour.dusk);
        if (evening.told.isNotEmpty && i > 5) break;
      }
      await evening.rest();
      expect(evening.told.last, BoardHour.dusk);
      expect(evening.told, isNot(contains(hour)));
    });
  }

  for (final hour in [BoardHour.night, BoardHour.sunset]) {
    for (final picture in [
      '${hour.name}_',
      'roofs_${hour.name}_',
      'lamp_${hour.name}',
    ]) {
      testWidgets('$picture lost three times as the ${hour.name} is asked for: '
          'the board is seen in the light it has, and the hour comes with its '
          'picture', (tester) async {
        final loud = AskedAgain.debugOnError;
        AskedAgain.debugOnError = null;
        addTearDown(() => AskedAgain.debugOnError = loud);
        addTearDown(() async => tester.pumpWidget(const SizedBox()));
        final lost = HeardBundle(lost: 'board/$picture', losses: 3);
        final evening = _Board(tester, pictures: lost);
        await evening.show(BoardHour.dusk);
        await evening.read();
        final dusk = evening._light.now.plate;
        await evening.show(hour);
        await evening.read();
        expect(lost.askedAgain, 1);
        expect(evening.seen, isTrue);
        expect(evening.hour, BoardHour.dusk);
        expect(evening._light.now.plate, same(dusk));
        await evening.show(hour);
        await tester.pump();
        expect(evening.seen, isTrue, reason: 'nor does it go for a moment');

        for (var i = 0; i < 4; i++) {
          await evening.rest();
        }
        expect(lost.askedAgain, 4);
        expect(evening.told.last, hour);
        expect(evening._light.now.plate, isNot(same(dusk)));
        expect(evening._light.now.all, everyElement(isNotNull));
      });
    }
  }

  testWidgets('back to the night in the middle of its own change: the night '
      'stands there in its own light', (tester) async {
    final evening = await board(tester, BoardHour.dusk);
    final dusk = evening._light.now.plate;
    await evening.show(BoardHour.night);
    await tester.pump(_ms * 400);
    await evening.show(BoardHour.dusk);
    await evening.show(BoardHour.night);
    await evening.rest();
    expect(evening.told, [BoardHour.dusk, BoardHour.night]);
    expect(evening.hour, BoardHour.night);
    expect(evening._light.now.plate, isNot(same(dusk)));
  });

  testWidgets('with reduced motion every hour is one step', (tester) async {
    final evening = await board(tester, BoardHour.dusk, still: true);
    for (final hour in [...BoardHour.values.skip(1), BoardHour.dusk]) {
      await evening.show(hour);
      await tester.pump();
      expect(evening.moonMoves, isFalse, reason: hour.name);
      expect(evening.light ?? 1, 1, reason: hour.name);
      await evening.rest();
      expect(evening.told.last, hour);
    }
  });
}
