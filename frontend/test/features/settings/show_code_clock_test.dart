import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/healing/healing.dart' show HealTiming;
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/primitives/clock_banner.dart';
import 'package:midnight_village/design_system/primitives/paper_card.dart';
import 'package:midnight_village/design_system/primitives/paper_scrap.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/primitives/qr_picture.dart';
import 'package:midnight_village/design_system/primitives/setting_row.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/domain/screen_table.dart'
    show AppScreen;
import 'package:midnight_village/features/game/presentation/shell/table_shell.dart';
import 'package:midnight_village/features/lobby/presentation/show_code_page.dart';
import 'package:midnight_village/features/settings/presentation/settings_opener.dart';

import '../../helpers/contract/server_json.dart';
import '../../helpers/finger.dart';
import '../../helpers/shell_setup.dart';
import '../../helpers/table_setup.dart';

// The page with the code has the clock of the stage it lies over: a player who
// shows the code still sees the time run. The page is held out to a friend, so
// it says nothing of this player: at night it is the same on every phone.

final _page = find.byType(ShowCodePage);
final _clock = find.descendant(of: _page, matching: find.byType(ClockBanner));
final _slip = find.descendant(of: _page, matching: find.byType(PaperScrap));
final _under = find.descendant(
  of: find.byType(TableShell),
  matching: find.byType(ClockBanner, skipOffstage: false),
  skipOffstage: false,
);

Future<void> _pass(WidgetTester tester, int milliseconds) async {
  for (var i = 0; i < milliseconds; i += 50) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// The phone of [me], [left] before its stage's deadline.
Future<ShellSetup> _game(
  WidgetTester tester,
  Map<String, dynamic> me, {
  Duration left = const Duration(seconds: 20),
  Size size = const Size(360, 640),
  double textScale = 1,
  HealTiming healTiming = testHealTiming,
}) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1
    ..viewPadding = const FakeViewPadding(top: 24, bottom: 16)
    ..padding = const FakeViewPadding(top: 24, bottom: 16);
  addTearDown(tester.view.reset);
  final deadline = me['deadline'] as String?;
  final s = await ShellSetup.pump(
    tester,
    me,
    learned: {...Cue.values},
    clock: deadline == null ? null : DateTime.parse(deadline).subtract(left),
    textScale: textScale,
    appRoutes: true,
    healTiming: healTiming,
    before: (s) => s.answerNightResultsSeen(),
  );
  await s.settle(tester);
  return s;
}

Future<void> _open(WidgetTester tester) async {
  await pressLikeAFinger(tester, find.byType(SettingsOpener));
  await _pass(tester, 600);
  await pressLikeAFinger(
    tester,
    find.widgetWithText(SettingRow, SettingsCopy.showCode),
  );
  await _pass(tester, 600);
  expect(_page, findsOneWidget);
}

/// The phone's own clock goes on by [seconds], and the frames with it.
Future<void> _run(WidgetTester tester, ShellSetup s, int seconds) async {
  for (var i = 0; i < seconds * 2; i++) {
    s.slept += const Duration(milliseconds: 500);
    await tester.pump(const Duration(milliseconds: 500));
  }
}

Future<void> _moves(
  WidgetTester tester,
  ShellSetup s,
  Map<String, dynamic> me,
) async {
  s
    ..answerMe(me)
    ..resume();
  if (me['phase'] == 'results') s.answerResults();
  await s.settle(tester);
}

/// What is written in [within], each with where it is.
List<String> _written(WidgetTester tester, Finder within) => [
  for (final e
      in find
          .descendant(
            of: within,
            matching: find.byType(RichText, skipOffstage: false),
            skipOffstage: false,
          )
          .evaluate())
    '${(e.widget as RichText).text.toPlainText()} ${_rect(e)}',
];

Rect _rect(Element e) {
  final box = e.renderObject! as RenderBox;
  return MatrixUtils.transformRect(
    box.getTransformTo(null),
    Offset.zero & box.size,
  );
}

/// All there is on the page, for the eye and for a screen reader: the words
/// and where they stand, the candle, and every node with all it says.
List<String> _all(WidgetTester tester) => [
  ..._written(tester, _page),
  for (final candle in tester.widgetList<ClockCandle>(
    find.descendant(of: _page, matching: find.byType(ClockCandle)),
  ))
    'candle ${candle.share}',
  for (final node in tester.semantics.simulatedAccessibilityTraversal())
    '${node.getSemanticsData()} ${node.rect}',
];

/// [name]'s recorded `/me/`, at the table and by the clock of [like]: the
/// roles were recorded in more than one game.
Map<String, dynamic> _at(String name, Map<String, dynamic> like) =>
    withValues(recordedMe(name), {
      for (final key in ['lobby_code', 'deadline', 'stage_started_at'])
        key: like[key],
    });

void main() {
  testWidgets('the vote, a name picked and not given: the page has the clock '
      'where the screen has it, and it runs on to 0', (tester) async {
    final s = await _game(tester, recordedMe('me_voting_picked'));
    final before = _written(tester, _under);
    final at = tester.getRect(_under);
    expect(before.join(), allOf(contains(VoteCopy.headline), contains('20 s')));
    await _open(tester);
    expect(_clock, findsOneWidget);
    expect(tester.getRect(_clock), at);
    expect(_written(tester, _clock), before);
    await _run(tester, s, 3);
    expect(_written(tester, _clock).join(), contains('17 s'));
    expect(_written(tester, _clock), _written(tester, _under));
    await _run(tester, s, 17);
    expect(_written(tester, _clock).join(), contains('0 s'));
    expect(_written(tester, _clock).join(), isNot(contains('10 s')));
    expect(s.screenOn(tester), AppScreen.vote);
    await s.close(tester);
  });

  testWidgets('past 0 the page asks the server nothing more', (tester) async {
    Future<int> asked({required bool open}) async {
      // As the app waits: the tests' own timing asks many times a second.
      final s = await _game(
        tester,
        recordedMe('me_voting_picked'),
        healTiming: const HealTiming(),
      );
      if (open) {
        await _open(tester);
      } else {
        await _pass(tester, 1296);
      }
      final was = s.http.requests.length;
      await _run(tester, s, 40);
      final now = s.http.requests.length - was;
      await s.close(tester);
      return now;
    }

    expect(await asked(open: true), await asked(open: false));
  });

  group('the night: the page is the same on every phone', () {
    final windows = <String, (List<String>, List<(String, String)>)>{
      'the first turn': (
        [
          'me_choose_prompt_window1_sleeper',
          'me_choose_prompt_doppelganger_look',
          'me_choose_doppelganger_followup',
          'me_choose_doppelganger_minion_followup',
        ],
        const [],
      ),
      'the second turn': (
        [
          'me_choose_prompt_villager',
          'me_choose_prompt_seer',
          'me_choose_prompt_robber',
          'me_choose_prompt_robber_keeps',
          'me_choose_prompt_troublemaker',
          'me_choose_prompt_drunk',
          'me_choose_prompt_insomniac',
          'me_choose_prompt_mason',
          'me_choose_prompt_minion',
          'me_choose_prompt_werewolf_lone',
          'me_choose_prompt_werewolf_pack',
          'me_choose_chosen',
          'me_window_2_doppelganger_acted',
        ],
        const [
          ('me_choose_prompt_seer', 'Cleo'),
          ('me_choose_prompt_seer', NightCopy.left),
          ('me_choose_prompt_troublemaker', 'Cleo'),
        ],
      ),
    };
    for (final MapEntry(key: name, value: (asleepFirst, picked))
        in windows.entries) {
      testWidgets('$name: whatever the role, awake or asleep, chosen or not, '
          'and past 0', (tester) async {
        final semantics = tester.ensureSemantics();
        final like = recordedMe(asleepFirst.first);
        final seen = <String, List<List<String>>>{};
        final under = <String>{};
        for (final (sample, pick) in [
          for (final sample in asleepFirst) (sample, null),
          ...picked,
        ]) {
          // Inside the first turn's own ten seconds.
          final s = await _game(
            tester,
            _at(sample, like),
            left: const Duration(seconds: 8),
          );
          if (pick != null) {
            await pressLikeAFinger(tester, find.text(pick).last);
            await _pass(tester, 600);
          }
          await _open(tester);
          final pages = seen['$sample, picked: $pick'] = [_all(tester)];
          under.add(tester.widget<ClockBanner>(_under).title);
          for (final seconds in [3, 6]) {
            await _run(tester, s, seconds);
            pages.add(_all(tester));
          }
          under.add(tester.widget<ClockBanner>(_under).title);
          expect(_slip, findsNothing);
          await s.close(tester);
        }
        final first = seen.values.first;
        expect(first.first.join(), contains(CommonCopy.nightTitle));
        expect(first[0].join(), contains('8 s'));
        expect(first[1].join(), contains('5 s'));
        expect(first[2].join(), contains('0 s'));
        for (final MapEntry(key: who, value: pages) in seen.entries) {
          expect(pages, first, reason: '$who, beside ${seen.keys.first}');
        }
        // What it must not say was there to be said, under it.
        expect(under.difference({CommonCopy.nightTitle}), isNotEmpty);
        if (picked.isNotEmpty) {
          expect(under.join(), contains(NightCopy.momentNone));
        }
        semantics.dispose();
      });
    }
  });

  testWidgets('the cards: one title for everybody, with the look\'s clock', (
    tester,
  ) async {
    final s = await _game(tester, recordedMe('me_look_stage'));
    await _open(tester);
    expect(
      _written(tester, _clock).join(),
      allOf(contains(CardCopy.headline), contains('20 s')),
    );
    await s.close(tester);
  });

  testWidgets('the waiting table: no banner', (tester) async {
    final s = await TableSetup.pump(
      tester,
      lobby: v2Lobby('detail_auto_deck_5'),
      viewer: 'Ben',
    );
    await _open(tester);
    expect(_clock, findsNothing);
    await s.close(tester);
  });

  testWidgets('a talk with no deadline: its title, and no number', (
    tester,
  ) async {
    final s = await _game(tester, recordedMe('me_talk_untimed'));
    await _open(tester);
    expect(tester.widget<ClockBanner>(_clock).countdown, isNull);
    expect(_written(tester, _clock), hasLength(1));
    await s.close(tester);
  });

  testWidgets('the stage changes under the page: the title and the clock with '
      'it; none at the end board', (tester) async {
    final s = await _game(tester, recordedMe('me_choose_prompt_seer'));
    await _open(tester);
    String clock() => _written(tester, _clock).join();
    expect(clock(), allOf(contains(CommonCopy.nightTitle), contains('20 s')));
    await _moves(tester, s, recordedMe('me_discussion_choose_seer'));
    expect(clock(), allOf(contains(TalkCopy.headline), contains('4:50')));
    expect(_slip, findsOneWidget);
    await _moves(tester, s, recordedMe('me_voting_unpicked'));
    expect(clock(), allOf(contains(VoteCopy.headline), contains('1:50')));
    await _moves(tester, s, recordedMe('me_results'));
    expect(_clock, findsNothing);
    expect(_page, findsOneWidget);
    await s.close(tester);
  });

  testWidgets('while the page is all there the screen under it is not drawn, '
      'and is as it was once the page goes', (tester) async {
    final s = await _game(tester, recordedMe('me_voting_picked'));
    final board = find.text(VoteCopy.headline);
    expect(board, findsOneWidget);
    final at = tester.getRect(board);
    await _open(tester);
    expect(board.evaluate(), hasLength(1));
    expect(find.descendant(of: _page, matching: board), findsOneWidget);
    await tester.binding.handlePopRoute();
    await _pass(tester, 600);
    expect(_page, findsNothing);
    expect(tester.getRect(board), at);
    await s.close(tester);
  });

  for (final size in const [Size(320, 568), Size(320, 640), Size(360, 640)]) {
    for (final scale in [1.0, 2.0]) {
      for (final (from, to) in [
        ('me_choose_prompt_seer', 'me_discussion_choose_seer'),
        ('me_talk_ready', 'me_voting_unpicked'),
      ]) {
        testWidgets('${size.width} x ${size.height}, text x$scale, $to: the '
            'picture and the code are whole between the clock and the slip', (
          tester,
        ) async {
          final s = await _game(
            tester,
            recordedMe(from),
            size: size,
            textScale: scale,
          );
          await _open(tester);
          await _moves(tester, s, recordedMe(to));
          Rect rect(Finder of) =>
              tester.getRect(find.descendant(of: _page, matching: of));
          final card = rect(find.byType(PaperCard));
          final picture = rect(find.byType(QrPicture));
          final code = rect(find.text(s.me['lobby_code'] as String));
          final clock = tester.getRect(_clock);
          final slip = tester.getRect(_slip);
          final close = rect(find.byType(PrimaryButton));
          expect(card.top, greaterThan(clock.bottom));
          expect(card.bottom, lessThan(slip.top));
          expect(slip.bottom, lessThanOrEqualTo(close.top));
          expect(card.left, greaterThanOrEqualTo(0));
          expect(card.right, lessThanOrEqualTo(size.width));
          for (final part in [picture, code]) {
            expect(card.expandToInclude(part), card);
          }
          expect(picture.width, moreOrLessEquals(picture.height));
          expect(picture.width, greaterThanOrEqualTo(size.width * 0.4));
          expect(tester.takeException(), isNull);
          await s.close(tester);
        });
      }
    }
  }
}
