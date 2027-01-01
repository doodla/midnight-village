// A lost tap's button on 04, 06, 08 and 09: "Try again" with what it sends
// under it, in the box the button had before the tap,
// whatever the name, the table and the text size.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';

import '../../../helpers/finger.dart';
import '../../../helpers/fit_checks.dart';
import '../../../helpers/sent_screens.dart';
import '../../../helpers/sheet/sheet_data.dart';
import '../../../helpers/shell_setup.dart';

final _button = find.byType(PrimaryButton).last;

/// A table, what is picked on it, and the words then on the button and under
/// "Try again".
typedef _Case = ({
  String name,
  Map<String, dynamic> Function() me,
  List<String> picks,
  String path,
  String asks,
  String under,
});

const _long = 'Rosalind Fairweather';
const _longer = 'Bartholomew Longname';

final _cases = <_Case>[
  (
    name: '04',
    me: () => recordedMe('me_look_stage'),
    picks: const [],
    path: '/ready/',
    asks: 'Ready',
    under: 'Ready',
  ),
  (
    name: '06, two center cards',
    me: () => recordedMe('me_choose_prompt_seer'),
    picks: const [NightCopy.middle, NightCopy.right],
    path: '/action/',
    asks: 'See Middle, Right',
    under: 'See Middle, Right',
  ),
  (
    name: '06, ten players',
    me: () => tenLong(recordedMe('me_choose_prompt_seer')),
    picks: const [_long],
    path: '/action/',
    asks: 'See $_long',
    under: 'See $_long',
  ),
  (
    name: '06, two of the longest names',
    me: () => tableOf(
      recordedMe('me_choose_prompt_troublemaker'),
      rename: {ana.name: _long, ben.name: _longer},
    ),
    picks: const [_long, _longer],
    path: '/action/',
    asks: 'Swap $_long, $_longer',
    under: 'Swap $_long, $_longer',
  ),
  (
    name: '08, three others ready',
    me: () =>
        pendingOnly(recordedMe('me_discussion_choose_seer'), {'Ana', 'Ben'}),
    picks: const [],
    path: '/ready/',
    asks: 'Ready to vote',
    under: 'Ready to vote',
  ),
  (
    name: '08, taken back',
    me: () => recordedMe('me_talk_ready'),
    picks: const [],
    path: '/ready/',
    asks: '1 of 5 ready',
    under: 'Take it back',
  ),
  (
    name: '09, three others in, no one',
    me: () => pendingOnly(recordedMe('me_voting_unpicked'), {'Ana', 'Ben'}),
    picks: const [VoteCopy.noOne],
    path: '/vote/',
    asks: 'Vote for no one',
    under: 'Vote for no one',
  ),
  (
    name: '09, a change',
    me: () => recordedMe('me_voting_locked'),
    picks: const ['Ben'],
    path: '/vote/',
    asks: 'Change to Ben',
    under: 'Change to Ben',
  ),
  (
    name: '09, ten players',
    me: () => tenLong(recordedMe('me_voting_unpicked')),
    picks: const [_long],
    path: '/vote/',
    asks: 'Vote for $_long',
    under: 'Vote for $_long',
  ),
];

void main() {
  for (final (size, scale) in const [
    (Size(360, 780), 1.0),
    (Size(360, 640), 1.6),
    (Size(360, 560), 1.0),
    (Size(360, 560), 1.6),
  ]) {
    for (final c in _cases) {
      testWidgets(
        '${c.name}, ${size.width.round()} by ${size.height.round()}, text x$scale',
        (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          final s = await ShellSetup.pump(
            tester,
            c.me(),
            learned: Cue.values.toSet(),
            textScale: scale,
            before: (s) => s.answerNightResultsSeen(),
          );
          await s.settle(tester);
          if (c.name == '04') await sentScreens.first.reach(tester);
          s.failPost(c.path);
          for (final pick in c.picks) {
            final row = c.path == '/vote/' ? voteRow(pick) : find.text(pick);
            await tester.ensureVisible(row.last);
            await tester.pump();
            await pressLikeAFinger(tester, row.last);
            await s.settle(tester);
          }
          Finder words(String text) =>
              find.descendant(of: _button, matching: find.text(text));
          expect(words(c.asks), findsOneWidget);
          final box = tester.getRect(_button);

          final post = '/onuw/games/${s.gameId}${c.path}';
          final answers = s.http.hold(method: 'POST', path: post);
          await pressLikeAFinger(tester, _button);
          expect(words(c.asks), findsOneWidget);
          expect(tester.getRect(_button).size, box.size, reason: 'on its way');
          answers.releaseAll();
          s.http.stopHolding(method: 'POST', path: post);
          await s.settle(tester);

          void lost(String when) {
            expect(tester.getRect(_button).size, box.size, reason: when);
            final again = tester.getRect(words(BannerCopy.tryAgain));
            final under = tester.getRect(words(c.under));
            expect(under.top, greaterThanOrEqualTo(again.bottom), reason: when);
            expect(
              under.bottom,
              lessThanOrEqualTo(tester.getRect(_button).bottom),
              reason: when,
            );
            expect(
              find.descendant(of: _button, matching: find.byType(Text)),
              findsNWidgets(2),
              reason: 'two lines, no more: $when',
            );
            expect(brokenWords(tester), isEmpty, reason: when);
            expect(tester.takeException(), isNull, reason: when);
          }

          lost('lost');
          expect(tester.getRect(_button), box);
          s.http.hold(method: 'POST', path: post);
          await pressLikeAFinger(tester, _button);
          lost('"Try again" on its way');
          s.http.stopHolding(method: 'POST', path: post);
          await s.close(tester);
        },
      );
    }
  }
}
