import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/healing/healing.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/primitives/clock_banner.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_screen.dart';

import '../../helpers/contract/contract_samples.dart';
import '../../helpers/finger.dart';
import '../../helpers/forgotten_phone.dart';
import '../../helpers/in_front.dart';
import '../../helpers/live_game_setup.dart';
import '../../helpers/mock_http_client.dart';
import '../../helpers/sleeping_table.dart';

const _talk = Duration(minutes: 45);
const _quiet = Duration(minutes: 30);

/// Opens a phone at a talk of [_talk] that has just begun.
Future<ForgottenPhone> _talking(WidgetTester tester) async {
  final began = tester.binding.clock.now().toUtc();
  final me = {
    ...recordedMe('me_discussion_choose_villager'),
    'stage_started_at': began.toIso8601String(),
    'deadline': began.add(_talk).toIso8601String(),
  };
  final phone = ForgottenPhone(tester, player: me['player_id'] as int)
    ..answerGame(me)
    ..http.answer(
      'POST',
      '/onuw/games/${me['game_id']}/ready/',
      ContractSamples.map('http/game/ready_talk'),
    );
  await phone.open(
    overrides: [
      phoneStopwatchProvider.overrideWithValue(
        stopwatchOf(tester.binding.clock.now),
      ),
    ],
  );
  phone.sleep.addListener(() => fail('the phone fell asleep, or woke'));
  return phone;
}

int? _secondsLeft(WidgetTester tester) =>
    tester.widget<ClockBanner>(find.byType(ClockBanner)).countdown?.secondsNow;

/// The talk is on the screen, awake, and its clock [quiet] further on than at
/// [before].
void _talkStands(ForgottenPhone phone, int before, Duration quiet) {
  final tester = phone.tester;
  expect(phone.sleep.asleep, isFalse);
  expect(find.text('${CommonCopy.wake}'), findsNothing);
  expect(inFront(tester.element(find.byType(TalkScreen))), isTrue);
  expect(phone.wakelock.isEnabled, isTrue);
  expect(_secondsLeft(tester), closeTo(before - quiet.inSeconds, 2));
}

/// The very first tap after the quiet is the button's own.
Future<void> _firstTapIsReady(ForgottenPhone phone) async {
  final ready = find.text('${TalkCopy.readyToVote}');
  expect(ready, findsOneWidget);
  final posts = phone.asked.where((a) => a.startsWith('POST')).length;
  await pressLikeAFinger(phone.tester, ready);
  await phone.pass(const Duration(seconds: 1));
  final sent = phone.asked.where((a) => a.startsWith('POST')).skip(posts);
  expect(sent, [endsWith('/ready/')]);
}

void main() {
  group('a running game never sleeps: a talk of half an hour with no phone '
      'touched', () {
    testWidgets('the line open', (tester) async {
      final phone = await _talking(tester);
      final before = _secondsLeft(tester)!;
      expect(before, closeTo(_talk.inSeconds, 5));
      expect(phone.up, isNotEmpty);

      await phone.pass(_quiet);
      _talkStands(phone, before, _quiet);
      await _firstTapIsReady(phone);
      await phone.close();
    });

    testWidgets('the line down, reads working', (tester) async {
      final phone = await _talking(tester);
      final before = _secondsLeft(tester)!;
      phone.noNetwork = true;
      for (final line in [...phone.up]) {
        await line.channel.close();
      }

      await phone.pass(_quiet);
      expect(phone.up, isEmpty);
      _talkStands(phone, before, _quiet);
      await _firstTapIsReady(phone);
      await phone.close();
    });

    testWidgets('away in the middle, and back', (tester) async {
      final phone = await _talking(tester);
      final before = _secondsLeft(tester)!;
      const third = Duration(minutes: 10);

      await phone.pass(third);
      phone.hide();
      await phone.pass(third);
      phone.comeBack();
      await phone.pass(const Duration(seconds: 3));
      _talkStands(phone, before, third * 2 + const Duration(seconds: 3));
      await phone.pass(third);
      _talkStands(phone, before, third * 3 + const Duration(seconds: 3));
      await _firstTapIsReady(phone);
      await phone.close();
    });
  });
}
