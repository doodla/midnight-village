import 'dart:async';
import 'dart:ui' show SemanticsAction, SemanticsActionEvent;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/wakelock/wakelock_service.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/features/game/presentation/shell/table_shell.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_screen.dart';
import 'package:midnight_village/features/game/presentation/shell/vote_screen.dart';

import '../../helpers/contract/contract_samples.dart';
import '../../helpers/fake_wakelock_service.dart';
import '../../helpers/finger.dart';
import '../../helpers/mock_http_client.dart';
import '../../helpers/shell_setup.dart';
import '../../helpers/table_setup.dart';

void main() {
  group('Keeping the screen awake (the table shell)', () {
    testWidgets('is on while the shell is shown, off when it is left', (
      tester,
    ) async {
      final s = await ShellSetup.pump(tester, recordedMe('me_look_stage'));
      expect(s.wakelock.isEnabled, isTrue);
      expect(s.wakelock.enableCount, 1);
      expect(s.wakelock.disableCount, 0);
      await s.close(tester);
      expect(s.wakelock.isEnabled, isFalse);
      expect(s.wakelock.disableCount, 1);
    });

    testWidgets('stays on as the game moves from screen to screen', (
      tester,
    ) async {
      final s = await ShellSetup.pump(
        tester,
        recordedMe('me_discussion_choose_seer'),
        before: (s) => s.answerNightResultsSeen(),
      );
      await s.settle(tester);
      expect(find.byType(TalkScreen), findsOneWidget);
      s.answerMe(recordedMe('me_voting_unpicked'));
      s.resume();
      await s.settle(tester);
      expect(find.byType(VoteScreen), findsOneWidget);
      expect(s.wakelock.isEnabled, isTrue);
      expect(s.wakelock.disableCount, 0);
      await s.close(tester);
    });

    testWidgets('is asked for again when the app comes back to the front', (
      tester,
    ) async {
      final s = await ShellSetup.pump(
        tester,
        recordedMe('me_discussion_choose_seer'),
        before: (s) => s.answerNightResultsSeen(),
      );
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pump();
      expect(s.wakelock.enableCount, 2);
      await s.close(tester);
    });

    testWidgets('a refusing platform changes nothing on screen', (
      tester,
    ) async {
      final s = await ShellSetup.pump(
        tester,
        recordedMe('me_discussion_choose_seer'),
        before: (s) => s.answerNightResultsSeen(),
        wakelock: FakeWakelockService(failing: true),
      );
      await s.settle(tester);
      expect(find.byType(TalkScreen), findsOneWidget);
      expect(tester.takeException(), isNull);
      await s.close(tester);
    });
  });

  group('PluginWakelockService', () {
    TestWidgetsFlutterBinding.ensureInitialized();

    test('swallows a missing plugin instead of throwing', () async {
      final service = PluginWakelockService();

      await service.enable('table');
      await service.disable('table');
    });

    testWidgets('a phone that opens into its seat holds the lock from its '
        'first touch', (tester) async {
      final safari = _Safari();
      final service = PluginWakelockService(toggle: safari.toggle);
      await service.enable('table');
      expect(safari.held, isFalse, reason: 'refused: nothing touched yet');

      await safari.tap(tester);
      expect(safari.held, isTrue);

      await safari.tap(tester);
      expect(safari.asked, 2, reason: 'held: a touch asks for nothing');
      await service.disable('table');
      expect(safari.held, isFalse);
    });

    testWidgets('a touch the browser does not count is not the last try', (
      tester,
    ) async {
      final safari = _Safari();
      final service = PluginWakelockService(toggle: safari.toggle);
      await service.enable('table');
      await safari.tap(tester, counts: false);
      expect(safari.held, isFalse);
      await safari.tap(tester);
      expect(safari.held, isTrue);
      await service.disable('table');
    });

    testWidgets('refused again on coming back, the next touch asks again', (
      tester,
    ) async {
      final safari = _Safari();
      final service = PluginWakelockService(toggle: safari.toggle);
      await service.enable('table');
      await safari.tap(tester);
      expect(safari.held, isTrue);

      safari.drop();
      await service.enable('table');
      expect(safari.held, isFalse);
      await safari.tap(tester);
      expect(safari.held, isTrue);
      await service.disable('table');
    });

    testWidgets("a screen reader's tap asks again too", (tester) async {
      final safari = _Safari();
      final service = PluginWakelockService(toggle: safari.toggle);
      await service.enable('table');
      safari.touched = true;
      tester.platformDispatcher.onSemanticsActionEvent!(
        SemanticsActionEvent(
          type: SemanticsAction.tap,
          viewId: tester.view.viewId,
          nodeId: 0,
        ),
      );
      await tester.pump();
      expect(safari.held, isTrue);
      await service.disable('table');
    });

    testWidgets('after the table is left a touch asks for nothing', (
      tester,
    ) async {
      final safari = _Safari();
      final service = PluginWakelockService(toggle: safari.toggle);
      await service.enable('table');
      await service.disable('table');

      await safari.tap(tester);
      expect(safari.asked, 1);
      expect(safari.held, isFalse);
    });

    testWidgets('nor when the refusal comes after leaving', (tester) async {
      final safari = _Safari()..answer = Completer<void>();
      final service = PluginWakelockService(toggle: safari.toggle);
      final asking = service.enable('table');
      final leaving = service.disable('table');
      safari.answer!.complete();
      await asking;
      await leaving;

      await safari.tap(tester);
      expect(safari.asked, 1);
      expect(safari.held, isFalse);
    });

    testWidgets('one table leaving does not end it for the next', (
      tester,
    ) async {
      final safari = _Safari();
      final service = PluginWakelockService(toggle: safari.toggle);
      await service.enable('old');
      await service.enable('new');
      await service.disable('old');

      await safari.tap(tester);
      expect(safari.held, isTrue);
      await service.disable('new');
      expect(safari.held, isFalse);
    });

    testWidgets('never has two calls out, and a late yes is let go after '
        'leaving', (tester) async {
      final safari = _Safari()
        ..touched = true
        ..answer = Completer<void>();
      final service = PluginWakelockService(toggle: safari.toggle);
      final asking = service.enable('old');
      unawaited(service.enable('new'));
      unawaited(service.disable('old'));
      unawaited(service.disable('new'));
      safari.answer!.complete();
      await asking;

      expect(safari.mostOut, 1);
      expect(safari.held, isFalse);
    });

    testWidgets('a guest seated late by a link holds it from the next touch', (
      tester,
    ) async {
      final safari = _Safari();
      final table = v2Lobby('detail_auto_deck_5');
      final code = table['code'] as String;
      final s = await TableSetup.pump(
        tester,
        signedInAs: 'Ben',
        userId: 42,
        route: '/join/$code',
        wakelock: PluginWakelockService(toggle: safari.toggle),
      );
      s.http.answer(
        'POST',
        '/lobbies/$code/join/',
        ContractSamples.map('http/lobby/joined'),
      );
      s.sitAt(table, 'Ben');
      await pressLikeAFinger(tester, find.text(JoinCopy.join));
      await s.settle(tester);
      await tester.pump(const Duration(seconds: 2));
      expect(find.byType(TableShell), findsOneWidget);
      expect(safari.held, isFalse, reason: 'refused: the tap was too long ago');

      await safari.tap(tester);
      expect(safari.held, isTrue);
      await s.close(tester);
    });
  });
}

/// Safari's rule: the lock is granted to a page that has just been touched,
/// or was granted it before; anything else is refused.
class _Safari {
  bool touched = false;
  bool held = false;
  int asked = 0;

  /// The most calls ever unanswered at once.
  int mostOut = 0;
  var _out = 0;

  /// Holds each answer back until it completes.
  Completer<void>? answer;

  var _grantedBefore = false;

  /// The page was put away and its earlier grant forgotten.
  void drop() {
    held = false;
    _grantedBefore = false;
  }

  /// A touch, which [counts] only once its last event is over.
  Future<void> tap(WidgetTester tester, {bool counts = true}) async {
    await tester.tapAt(Offset.zero);
    touched = counts;
    await tester.pump(const Duration(milliseconds: 1));
    touched = false;
  }

  Future<void> toggle({required bool enable}) async {
    if (enable) asked++;
    if (++_out > mostOut) mostOut = _out;
    final granted = !enable || touched || _grantedBefore;
    await answer?.future;
    _out--;
    if (!granted) throw StateError('NotAllowedError, Permission was denied');
    held = enable;
    _grantedBefore |= enable;
  }
}
