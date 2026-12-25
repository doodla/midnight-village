import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/sleep/table_sleep.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/primitives/paper_piece.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/features/game/presentation/shell/end_screen.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_screen.dart';
import 'package:midnight_village/features/lobby/presentation/at_table_screen.dart';

import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/finger.dart';
import '../../../helpers/forgotten_phone.dart';
import '../../../helpers/live_game_setup.dart';
import '../../../helpers/mock_http_client.dart';
import '../../../helpers/outcome_samples.dart';
import '../../../helpers/screen_sweep.dart';
import '../../../helpers/sleeping_table.dart';

/// The paper over a table that sleeps: "Tap to wake", at the foot.

const _minute = Duration(minutes: 1);
const _small = Size(360, 640);

final _paper = find.ancestor(
  of: find.text('${CommonCopy.wake}'),
  matching: find.byType(PaperPiece),
);

enum _Place {
  tableHost(TableCopy.start),
  tableGuest(null),
  endHost(EndCopy.playAgain),
  endGuest(EndCopy.playAgain);

  const _Place(this.main);

  /// The words of the button the paper lies on.
  final Words? main;

  bool get host => this == tableHost || this == endHost;
  bool get atTable => this == tableHost || this == tableGuest;
}

Future<ForgottenPhone> _openAt(
  WidgetTester tester,
  _Place place, {
  Size size = _small,
}) async {
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  sweepPhone(tester, size);
  final results = recordedResults('results');
  final me = resultsMeFor(
    results,
    viewer: place.host ? 'Ana' : 'Ben',
    host: 'Ana',
  );
  final phone = ForgottenPhone(
    tester,
    player: place.atTable ? 1 : me['player_id'] as int,
  );
  place.atTable
      ? phone.answerTable(host: place.host)
      : phone.answerGame(me, host: place.host);
  await phone.open();
  expect(find.byType(place.atTable ? AtTableView : EndScreen), findsOneWidget);
  await phone.pass(const Duration(seconds: 30));
  return phone;
}

Future<ForgottenPhone> _asleepAt(
  WidgetTester tester,
  _Place place, {
  Size size = _small,
}) async {
  final phone = await _openAt(tester, place, size: size);
  expect(_paper, findsNothing);
  phone.tableSleeps();
  await phone.pass(_minute);
  expect(_paper, findsOneWidget);
  return phone;
}

Iterable<String> _sentBy(ForgottenPhone phone) =>
    phone.asked.where((r) => !r.startsWith('GET'));

void main() {
  for (final place in _Place.values) {
    testWidgets('a tap anywhere wakes and presses nothing (${place.name})', (
      tester,
    ) async {
      final phone = await _openAt(tester, place);
      final spots = [
        if (place.main case final main?) tester.getCenter(find.text('$main')),
        tester.getCenter(find.text('${CommonCopy.leave}')),
        const Offset(20, 20),
        const Offset(180, 320),
        const Offset(340, 630),
      ];
      final sent = _sentBy(phone).length;
      for (final spot in spots) {
        phone.tableSleeps();
        await phone.pass(_minute);
        expect(_paper, findsOneWidget);
        await pressAtLikeAFinger(tester, spot);
        await tester.pump();
        expect(_paper, findsNothing, reason: 'gone at once, at $spot');
        await phone.pass(const Duration(seconds: 3));
        expect(phone.sleep.asleep, isFalse);
        expect(phone.up, isNotEmpty);
        expect(_sentBy(phone), hasLength(sent), reason: 'at $spot');
        expect(find.text('${TableCopy.stay}'), findsNothing);
      }
      await phone.close();
    });

    testWidgets('the paper lies over the main button (${place.name})', (
      tester,
    ) async {
      for (final size in [_small, const Size(412, 915)]) {
        final phone = await _asleepAt(tester, place, size: size);
        final paper = tester.getRect(_paper);
        final screen = Offset.zero & size;
        expect(screen.expandToInclude(paper), screen);
        expect(paper.top, greaterThan(size.height * 0.75));
        if (place.main case final main?) {
          final button = tester.getRect(
            find.ancestor(
              of: find.text('$main'),
              matching: find.byType(PrimaryButton),
            ),
          );
          expect(paper.expandToInclude(button), paper);
          expect(paper.height, lessThan(button.height + 20));
          expect(paper.width, lessThan(button.width + 20));
        }
        await phone.close();
      }
    });

    testWidgets('a screen reader finds only the paper (${place.name})', (
      tester,
    ) async {
      final reader = tester.ensureSemantics();
      final phone = await _asleepAt(tester, place);
      final heard = <SemanticsNode>[];
      void visit(SemanticsNode node) {
        final data = node.getSemanticsData();
        if (data.label.isNotEmpty || data.actions != 0) heard.add(node);
        node.visitChildren((child) {
          visit(child);
          return true;
        });
      }

      visit(
        tester.binding.rootPipelineOwner.semanticsOwner?.rootSemanticsNode ??
            tester.getSemantics(_paper),
      );
      expect(heard.map((n) => n.label), ['${CommonCopy.wake}']);
      tester.platformDispatcher.onSemanticsActionEvent!(
        SemanticsActionEvent(
          type: SemanticsAction.tap,
          viewId: tester.view.viewId,
          nodeId: heard.single.id,
        ),
      );
      await tester.pump();
      expect(_paper, findsNothing);
      await phone.pass(const Duration(seconds: 3));
      expect(phone.sleep.asleep, isFalse);
      reader.dispose();
      await phone.close();
    });
  }

  testWidgets('the second half of a double tap does not press Start; a tap '
      'after it does', (tester) async {
    final phone = await _asleepAt(tester, _Place.tableHost);
    phone.http.answer(
      'POST',
      '/onuw/lobbies/$sleepyCode/start/',
      ContractSamples.map('http/game/started_with_look'),
      status: 201,
    );
    final start = tester.getCenter(_paper);
    await tester.tapAt(start);
    await tester.pump(const Duration(milliseconds: 120));
    await tester.tapAt(start);
    await tester.pump(const Duration(milliseconds: 40));
    expect(_sentBy(phone), isEmpty);

    await tester.pump(const Duration(milliseconds: 400));
    await pressAtLikeAFinger(tester, start);
    await tester.pump();
    expect(_sentBy(phone), ['POST /onuw/lobbies/$sleepyCode/start/']);
    await phone.close();
  });

  for (final place in [_Place.tableGuest, _Place.endGuest]) {
    testWidgets('a game somebody else started while the phone slept: one tap '
        'and it is in it (${place.name})', (tester) async {
      final phone = await _asleepAt(tester, place);
      final me = {
        ...recordedMe('me_discussion_choose_seer'),
        'player_id': phone.player,
        'game_id': '00000000-0000-4000-a000-000000000009',
        'is_host': false,
      };
      phone
        ..closesWith = ((_) => null)
        ..answerGame(me, host: false)
        ..http.answer(
          'POST',
          '/onuw/games/${me['game_id']}/night-results/seen/',
          recordedMe('night_results_seen_in_talk'),
        );
      await phone.expectQuietFor(_minute);
      expect(find.byType(TalkScreen), findsNothing);

      await pressAtLikeAFinger(tester, tester.getCenter(_paper));
      await phone.pass(const Duration(seconds: 5));
      expect(find.byType(TalkScreen), findsOneWidget);
      expect(_paper, findsNothing);
      await phone.close();
    });
  }

  testWidgets('no line opens: the page is live meanwhile, then the paper is '
      'back', (tester) async {
    final phone = await _asleepAt(tester, _Place.tableHost);
    phone
      ..noNetwork = true
      ..noAnswers = true;
    await pressAtLikeAFinger(tester, tester.getCenter(_paper));
    await phone.pass(const Duration(seconds: 5));
    expect(_paper, findsNothing);
    await phone.pass(TableSleep.wishLasts);
    expect(_paper, findsOneWidget);
    await phone.close();
  });

  testWidgets('the page under the paper stands still', (tester) async {
    final phone = await _asleepAt(tester, _Place.endHost);
    for (var s = 0; s < 40; s++) {
      expect(tester.binding.hasScheduledFrame, isFalse, reason: '$s s');
      await tester.pump(const Duration(seconds: 1));
    }
    await phone.close();
  });

  for (final reduced in [false, true]) {
    testWidgets(
      reduced
          ? 'with reduced motion the paper is there at once'
          : 'the paper fades in',
      (tester) async {
        tester.platformDispatcher.accessibilityFeaturesTestValue =
            FakeAccessibilityFeatures(disableAnimations: reduced);
        addTearDown(
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
        );
        final phone = await _openAt(tester, _Place.tableHost);
        phone.sleep.saidByLine();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 20));
        final ink = tester
            .widget<FadeTransition>(
              find
                  .ancestor(of: _paper, matching: find.byType(FadeTransition))
                  .first,
            )
            .opacity
            .value;
        expect(ink, reduced ? 1 : lessThan(1));
        await phone.close();
      },
    );
  }

  testWidgets('at twice the text size its words are whole and on the screen', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    for (final place in _Place.values) {
      final phone = await _asleepAt(tester, place);
      final words = tester.getRect(find.text('${CommonCopy.wake}'));
      final paper = tester.getRect(_paper);
      expect(paper.expandToInclude(words), paper);
      expect(
        (Offset.zero & _small).expandToInclude(paper),
        Offset.zero & _small,
      );
      expect(tester.takeException(), isNull);
      await phone.close();
    }
  });
}
