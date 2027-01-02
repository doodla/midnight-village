import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/board/board_card.dart';
import 'package:midnight_village/design_system/board/board_hour.dart';
import 'package:midnight_village/design_system/board/board_light.dart';
import 'package:midnight_village/design_system/board/board_sign.dart';
import 'package:midnight_village/design_system/board/board_title.dart';
import 'package:midnight_village/design_system/board/bold_night.dart';
import 'package:midnight_village/design_system/board/pick_card.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';

import '../../helpers/sheet/sheet_data.dart';
import 'bold_harness.dart';

const _frame = Duration(microseconds: 16667);

/// What is painted from here on, each by the nearest of the board's own
/// widgets it stands in.
class _Paints {
  final _by = <(Type, Type), int>{};
  var frames = 0;

  /// How often anything of kind [painted] in a [part] of the board was.
  int of(Type part, [Type? painted]) => _by.entries
      .where((e) => e.key.$1 == part && (painted ?? e.key.$2) == e.key.$2)
      .fold(0, (sum, e) => sum + e.value);

  int get all => _by.values.fold(0, (sum, n) => sum + n);

  static const _parts = {
    BoardLight,
    BoardSign,
    BoardTitle,
    BoardPiece,
    HandCard,
    HeldFace,
    PickCard,
    BoldNight,
  };

  void _count(RenderObject object) {
    Type part = Object;
    if (object.debugCreator case DebugCreator(:final element)) {
      element.visitAncestorElements((above) {
        part = above.widget.runtimeType;
        return !_parts.contains(part);
      });
    }
    final key = (part, object.runtimeType);
    _by[key] = (_by[key] ?? 0) + 1;
  }

  /// Does [what] and lets the board go on until nothing on it moves.
  Future<void> during(WidgetTester tester, Future<void> Function() what) async {
    _by.clear();
    frames = 0;
    debugOnProfilePaint = _count;
    try {
      await what();
      do {
        await tester.pump(_frame);
        frames++;
      } while (tester.binding.hasScheduledFrame && frames < 400);
    } finally {
      debugOnProfilePaint = null;
    }
  }

  @override
  String toString() => '$frames frames, $all paints: $_by';
}

/// The frames [time] takes.
int _framesOf(Duration time) =>
    (time.inMicroseconds / _frame.inMicroseconds).ceil();

void main() {
  /// Ten friends at [hour], everything there and still.
  Future<BoldHarness> ten(WidgetTester tester, BoardHour hour) async {
    final board = BoldHarness(
      tenLong(recordedMe('me_choose_prompt_seer')),
      hour: hour,
    );
    await board.pump(tester);
    await board.settle(tester);
    return board;
  }

  testWidgets('nightfall paints what moves and fades, and nothing beside it', (
    tester,
  ) async {
    final board = await ten(tester, BoardHour.dusk);
    final paints = _Paints();
    await paints.during(
      tester,
      () => board.tell(tester, () => board.hour = BoardHour.night),
    );
    final why = '$paints';
    final fading = _framesOf(BoardHour.night.light);

    // The lamp there is stands under the coming one, which fades in: 46 and 85
    // before each had a layer of its own.
    expect(paints.of(BoardLight, RenderStack), lessThan(8), reason: why);
    expect(
      paints.of(BoardLight, RenderImage),
      lessThanOrEqualTo(fading + 4),
      reason: why,
    );
    // The moon on its way, the coming plate and its roofs.
    expect(
      paints.of(BoardLight, RenderCustomPaint),
      lessThanOrEqualTo(3 * fading + 20),
      reason: why,
    );
    for (final part in [BoardPiece, BoardSign, BoardTitle, HandCard]) {
      expect(paints.of(part), 0, reason: '$part: $why');
    }
    // 199 while the lamp waited for the light before it swung.
    expect(paints.frames, lessThanOrEqualTo(165), reason: why);
  });

  testWidgets('the own card on its way paints itself alone', (tester) async {
    await ten(tester, BoardHour.night);
    final paints = _Paints();
    void alone() {
      final why = '$paints';
      // 24 as the card went back: every other card, twice.
      expect(paints.of(BoldNight, RenderTransform), 0, reason: why);
      for (final part in [BoardLight, BoardPiece, BoardSign, BoardTitle]) {
        expect(paints.of(part), 0, reason: '$part: $why');
      }
      // 272 as the card went back. What it says is painted once ([HeldFace]),
      // and its dip under the finger is over in a dozen frames ([PickCard]).
      expect(
        paints.all - paints.of(HeldFace) - paints.of(PickCard),
        lessThan(120),
        reason: why,
      );
      expect(paints.of(PickCard, RenderTransform), lessThan(14), reason: why);
    }

    late TestGesture finger;
    await paints.during(tester, () async {
      finger = await tester.startGesture(
        tester.getCenter(find.byKey(BoldNight.ownKey)),
      );
      await tester.pump(const Duration(milliseconds: 200));
    });
    final words = find.descendant(
      of: find.byType(HandCard),
      matching: find.descendant(
        of: find.byType(HeldFace),
        matching: find.byType(RichText),
      ),
    );
    expect(
      paints.of(HeldFace, RenderParagraph),
      tester.widgetList(words).length,
      reason: 'its words, once',
    );
    alone();
    await paints.during(tester, finger.up);
    expect(paints.of(HeldFace), 0);
    alone();
  });

  testWidgets('a second that goes by paints the number alone', (tester) async {
    final board = await ten(tester, BoardHour.night);
    final paints = _Paints();
    await paints.during(
      tester,
      () => board.tell(tester, () => board.seconds--),
    );
    final why = '$paints';
    expect(paints.frames, 1);
    expect(paints.of(BoardTitle, RenderParagraph), 1, reason: why);
    expect(paints.all, lessThan(10), reason: why);
    for (final part in [BoardLight, BoardPiece, BoardSign, HandCard]) {
      expect(paints.of(part), 0, reason: '$part: $why');
    }
    expect(paints.of(BoldNight, RenderTransform), 0, reason: why);
  });
}
