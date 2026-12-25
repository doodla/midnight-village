import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/primitives/art_picture.dart';
import 'package:midnight_village/features/game/presentation/end/try_slip.dart';
import 'package:midnight_village/features/game/presentation/end/try_wolves.dart';

import '../../../helpers/end_board_pump.dart';
import '../../../helpers/finger.dart';
import '../../../helpers/outcome_samples.dart';

const _wolves = 'results_minion_no_werewolves';
const _seer = 'results_werewolves_win';

Finder get _big => find.byKey(TryWolves.bigKey);
Finder get _slip => find.byKey(TrySlip.slipKey);

/// On the board, on no button.
const _onBoard = Offset(195, 300);

Future<void> _show(
  WidgetTester tester,
  String sample, {
  bool reveal = true,
  bool reduceMotion = false,
  VoidCallback? onPlayAgain,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await pumpEndBoardOn(
    tester,
    recordedResults(sample),
    reveal: reveal,
    reduceMotion: reduceMotion,
    onPlayAgain: onPlayAgain,
  );
}

/// Skips the reveal with a touch, as a player does.
Future<void> _skip(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 100));
  await tester.tapAt(_onBoard);
  await tester.pump();
  await tester.pump();
}

Future<void> _rise(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 420));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 600));
}

Finder _face(String name) => find.byWidgetPredicate(
  (w) => w is ArtPicture && w.image.path.contains('try_$name'),
);

void main() {
  tearDown(() {
    TryWolves.on = false;
    TrySlip.when = '';
  });

  group('no Werewolf among the players', () {
    setUp(() => TryWolves.on = true);

    testWidgets('the center Werewolves rise once the reveal is over, and go', (
      tester,
    ) async {
      await _show(tester, _wolves);
      expect(_big, findsNothing);
      await _skip(tester);
      expect(_big, findsNothing);
      await _rise(tester);
      expect(_big, findsNWidgets(2));
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(_big, findsNothing);
      expect(_face('wake1'), findsOneWidget);
      expect(_face('wake2'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a touch ends it at once', (tester) async {
      await _show(tester, _wolves);
      await _skip(tester);
      await _rise(tester);
      await tester.tapAt(_onBoard);
      await tester.pump();
      expect(_big, findsNothing);
      expect(_face('wake1'), findsOneWidget);
    });

    testWidgets('a button works while they are up', (tester) async {
      var pressed = 0;
      await _show(tester, _wolves, onPlayAgain: () => pressed++);
      await _skip(tester);
      await _rise(tester);
      expect(_big, findsNWidgets(2));
      await pressLikeAFinger(tester, find.text(EndCopy.playAgain));
      await tester.pump();
      expect(pressed, 1);
      expect(_big, findsNothing);
    });

    testWidgets('What happened before they rise: they do not', (tester) async {
      await _show(tester, _wolves);
      await _skip(tester);
      await pressLikeAFinger(tester, find.text(EndCopy.whatHappened));
      await tester.pump();
      await _rise(tester);
      expect(_big, findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('reduced motion: only the faces', (tester) async {
      await _show(tester, _wolves, reduceMotion: true);
      await _rise(tester);
      expect(_big, findsNothing);
      expect(_face('wake1'), findsOneWidget);
    });

    testWidgets('a Werewolf among the players: nothing', (tester) async {
      await _show(tester, _seer);
      await _skip(tester);
      await _rise(tester);
      expect(_big, findsNothing);
      expect(_face('sleep1'), findsNothing);
    });

    testWidgets('off without the switch', (tester) async {
      TryWolves.on = false;
      await _show(tester, _wolves);
      await _skip(tester);
      await _rise(tester);
      expect(_big, findsNothing);
      expect(_face('wake1'), findsNothing);
    });
  });

  group('the Seer who was right', () {
    setUp(() => TrySlip.when = 'tap');

    Future<void> settle(WidgetTester tester) async {
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 20));
    }

    testWidgets('comes at the first touch on the still board', (tester) async {
      await _show(tester, _seer);
      await _skip(tester);
      await settle(tester);
      expect(_slip, findsNothing, reason: 'the touch that ended the reveal');
      await tester.tapAt(_onBoard);
      await settle(tester);
      expect(_slip, findsOneWidget);
      expect(find.bySemanticsLabel("Ana saw Cleo's Werewolf."), findsOneWidget);
    });

    testWidgets("a button's own press is no touch on the board", (
      tester,
    ) async {
      var pressed = 0;
      await _show(tester, _seer, reveal: false, onPlayAgain: () => pressed++);
      await pressLikeAFinger(tester, find.text(EndCopy.playAgain));
      await settle(tester);
      expect(pressed, 1);
      expect(_slip, findsNothing);
    });

    testWidgets('comes by itself after its time', (tester) async {
      TrySlip.when = '900';
      await _show(tester, _seer, reveal: false);
      await tester.pump(const Duration(milliseconds: 880));
      expect(_slip, findsNothing);
      await tester.pump(const Duration(milliseconds: 40));
      await settle(tester);
      expect(_slip, findsOneWidget);
    });

    testWidgets('goes for What happened and is back with the board', (
      tester,
    ) async {
      await _show(tester, _seer, reveal: false);
      await tester.tapAt(_onBoard);
      await settle(tester);
      await pressLikeAFinger(tester, find.text(EndCopy.whatHappened));
      await tester.pump();
      expect(_slip, findsNothing);
      await pressLikeAFinger(tester, find.text(EndCopy.backToResult));
      await settle(tester);
      expect(_slip, findsOneWidget);
    });

    testWidgets('reduced motion: it lies there', (tester) async {
      await _show(tester, _seer, reduceMotion: true);
      await tester.pump();
      await tester.pump();
      expect(_slip, findsOneWidget);
    });

    testWidgets('no such Seer, or no switch: nothing', (tester) async {
      await _show(tester, 'results', reveal: false);
      await tester.tapAt(_onBoard);
      await settle(tester);
      expect(_slip, findsNothing);
      TrySlip.when = '';
      await tester.pumpWidget(const SizedBox());
      await _show(tester, _seer, reveal: false);
      await tester.tapAt(_onBoard);
      await settle(tester);
      expect(_slip, findsNothing);
    });
  });
}
