import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/primitives/clock_banner.dart';
import 'package:midnight_village/design_system/primitives/paper_card.dart';
import 'package:midnight_village/design_system/primitives/paper_scrap.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/primitives/qr_picture.dart';
import 'package:midnight_village/design_system/primitives/setting_row.dart';
import 'package:midnight_village/design_system/skin/dress.dart';
import 'package:midnight_village/design_system/skin/ground.dart';
import 'package:midnight_village/design_system/skin/ground_scope.dart';
import 'package:midnight_village/design_system/skin/skin_theme.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/domain/screen_table.dart'
    show AppScreen;
import 'package:midnight_village/features/lobby/presentation/show_code_page.dart';
import 'package:midnight_village/features/settings/presentation/settings_layer.dart';
import 'package:midnight_village/features/settings/presentation/settings_opener.dart';
import 'package:midnight_village/features/settings/presentation/settings_sheet.dart';

import '../../helpers/finger.dart';
import '../../helpers/game_events.dart';
import '../../helpers/pump_skinned.dart';
import '../../helpers/shell_setup.dart';
import '../../helpers/table_setup.dart';

// "Show the code" in the settings: the table's code on a page of its own, for
// a friend who comes late, also in the middle of a game.

final _cog = find.byType(SettingsOpener);
final _sheet = find.byType(SettingsSheet);
final _row = find.widgetWithText(SettingRow, SettingsCopy.showCode);
final _page = find.byType(ShowCodePage);
final _slip = find.descendant(of: _page, matching: find.byType(PaperScrap));
final _close = find.widgetWithText(PrimaryButton, RoleSheetCopy.close);
final _onPage = find.descendant(of: _page, matching: _close);

void _phone(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Future<void> _pass(WidgetTester tester, int milliseconds) async {
  for (var i = 0; i < milliseconds; i += 50) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<ShellSetup> _game(
  WidgetTester tester,
  Map<String, dynamic> me, {
  double textScale = 1,
  bool still = false,
}) async {
  final s = await ShellSetup.pump(
    tester,
    me,
    learned: {...Cue.values},
    textScale: textScale,
    disableAnimations: still,
    appRoutes: true,
    before: (s) => s.answerNightResultsSeen(),
  );
  await s.settle(tester);
  return s;
}

Future<void> _open(WidgetTester tester) async {
  await pressLikeAFinger(tester, _cog);
  await _pass(tester, 600);
  await pressLikeAFinger(tester, _row);
  await _pass(tester, 600);
  expect(_page, findsOneWidget);
}

/// The server is at [me], and this phone hears of it.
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

Future<void> _back(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await _pass(tester, 600);
}

/// Every word drawn on the page, and what a reader is told on it.
List<String> _words(WidgetTester tester) => [
  for (final e
      in find
          .descendant(of: _page, matching: find.byType(Text))
          .hitTestable()
          .evaluate())
    (e.widget as Text).data!,
];

String _linkOf(WidgetTester tester, Finder within) => tester
    .widget<QrPicture>(
      find.descendant(of: within, matching: find.byType(QrPicture)),
    )
    .data;

void main() {
  group('the row', () {
    for (final viewer in ['Ana', 'Ben']) {
      testWidgets('is the first of the settings at a table: 02, $viewer', (
        tester,
      ) async {
        final s = await TableSetup.pump(
          tester,
          lobby: v2Lobby('detail_auto_deck_5'),
          viewer: viewer,
        );
        await pressLikeAFinger(tester, _cog);
        await s.settle(tester);
        expect(find.byType(SettingRow).first.evaluate(), _row.evaluate());
        await s.close(tester);
      });
    }

    for (final sample in [
      'me_look_stage',
      'me_choose_prompt_seer',
      'me_choose_prompt_villager',
      'me_talk_results_seen',
      'me_voting_picked',
      'me_results',
    ]) {
      testWidgets('is the first in a game: $sample', (tester) async {
        final s = await _game(tester, recordedMe(sample));
        await pressLikeAFinger(tester, _cog);
        await _pass(tester, 600);
        expect(find.byType(SettingRow).first.evaluate(), _row.evaluate());
        await s.close(tester);
      });
    }

    testWidgets('is not there on 01: no table, no code', (tester) async {
      final s = await TableSetup.pump(tester);
      await pressLikeAFinger(tester, _cog);
      await s.settle(tester);
      expect(_sheet, findsOneWidget);
      expect(_row, findsNothing);
      await s.close(tester);
    });
  });

  group('the page', () {
    testWidgets('has the link 02 has, the code and Close, and nothing else', (
      tester,
    ) async {
      final s = await TableSetup.pump(
        tester,
        lobby: v2Lobby('detail_auto_deck_5'),
        viewer: 'Ben',
      );
      final on02 = tester.widget<QrPicture>(find.byType(QrPicture)).data;
      await _open(tester);
      expect(_linkOf(tester, _page), on02);
      expect(_words(tester), [s.code, RoleSheetCopy.close]);
      expect(_slip.hitTestable(), findsNothing);
      await s.close(tester);
    });

    testWidgets('where the app knows no web address it has the code alone, '
        'as 02 does', (tester) async {
      final s = await TableSetup.pump(
        tester,
        lobby: v2Lobby('detail_auto_deck_5'),
        viewer: 'Ben',
        webAddress: false,
      );
      await _open(tester);
      expect(find.byType(QrPicture), findsNothing);
      expect(_words(tester), [s.code, RoleSheetCopy.close]);
      await s.close(tester);
    });

    for (final size in const [Size(320, 568), Size(360, 640), Size(412, 915)]) {
      for (final scale in [1.0, 2.0]) {
        testWidgets('${size.width} x ${size.height}, text x$scale: Close is '
            'where the sheet\'s was; the picture is two thirds of the width; '
            'the card is in the middle, clear of the slip', (tester) async {
          _phone(tester, size);
          tester.view.viewPadding = const FakeViewPadding(top: 24, bottom: 16);
          tester.view.padding = const FakeViewPadding(top: 24, bottom: 16);
          final me = recordedMe('me_choose_prompt_seer');
          final s = await _game(tester, me, textScale: scale);
          await pressLikeAFinger(tester, _cog);
          await _pass(tester, 600);
          final was = tester.getRect(_close);
          await pressLikeAFinger(tester, _row);
          await _pass(tester, 600);
          expect(tester.getRect(_onPage), was);

          // As it is drawn, not as it was laid out: the card may be shrunk, on
          // a small phone by the clock over it.
          final side = tester.getRect(
            find.descendant(of: _page, matching: find.byType(QrPicture)),
          );
          final whole = math.min<double>(300, size.width * 2 / 3);
          expect(
            side.width,
            size.height > 800
                ? moreOrLessEquals(whole)
                : inInclusiveRange(
                    whole * (size.height < 600 ? 0.85 : 0.98),
                    whole + 0.01,
                  ),
          );
          expect(side.height, moreOrLessEquals(side.width));

          await _moves(tester, s, recordedMe('me_discussion_choose_seer'));
          final card = tester.getRect(
            find.descendant(of: _page, matching: find.byType(PaperCard)),
          );
          final slip = tester.getRect(_slip);
          final clock = tester.getRect(
            find.descendant(of: _page, matching: find.byType(ClockBanner)),
          );
          expect(card.top, greaterThan(clock.bottom));
          expect(card.bottom, lessThan(slip.top));
          expect(slip.bottom, lessThanOrEqualTo(was.top));
          expect(slip.left, greaterThanOrEqualTo(0));
          expect(slip.right, lessThanOrEqualTo(size.width));
          expect(tester.getRect(_onPage), was);
          final middle = (clock.bottom + was.top) / 2;
          if (size.height > 800) {
            expect(card.center.dy, moreOrLessEquals(middle, epsilon: Space.sm));
          }
          expect(tester.takeException(), isNull);
          await s.close(tester);
        });
      }
    }

    testWidgets('with less movement it is there, and away, at once', (
      tester,
    ) async {
      final s = await _game(
        tester,
        recordedMe('me_talk_results_seen'),
        still: true,
      );
      await pressLikeAFinger(tester, _cog);
      await tester.pump();
      await pressLikeAFinger(tester, _row);
      await tester.pump();
      double seen() => tester
          .widget<FadeTransition>(
            find
                .ancestor(of: _page, matching: find.byType(FadeTransition))
                .first,
          )
          .opacity
          .value;
      expect(seen(), 1);
      await pressLikeAFinger(tester, _onPage);
      await tester.pump();
      expect(_page, findsNothing);
      await s.close(tester);
    });
  });

  group('closed', () {
    for (final way in ['Close', 'Back', 'the slip']) {
      testWidgets(
        'by $way the game is there and the settings closed'
        '${way == 'the slip' ? '' : ', a card picked still picked, not sent'}',
        (tester) async {
          _phone(tester, const Size(360, 640));
          final me = recordedMe('me_choose_prompt_seer');
          final s = await _game(tester, me);
          await pressLikeAFinger(tester, find.text('Cleo').last);
          await _pass(tester, 600);
          int sent() => s.http.requests.where((r) => r.method != 'GET').length;
          final was = sent();
          await _open(tester);
          if (way == 'the slip') {
            s
              ..answerMe(recordedMe('me_discussion_choose_seer'))
              ..resume();
            await s.settle(tester);
            await pressLikeAFinger(tester, _slip);
            await _pass(tester, 600);
            expect(s.screenOn(tester), AppScreen.talk);
          } else if (way == 'Back') {
            await _back(tester);
          } else {
            await pressLikeAFinger(tester, _onPage);
            await _pass(tester, 600);
          }
          expect(_page, findsNothing);
          expect(_sheet, findsNothing);
          expect(_cog.hitTestable(), findsOneWidget);
          if (way != 'the slip') {
            expect(sent(), was);
            expect(s.screenOn(tester), AppScreen.nightBoard);
            expect(
              tester
                  .widget<PrimaryButton>(
                    find.byType(PrimaryButton).hitTestable(),
                  )
                  .label,
              NightCopy.see.fill({'cards': 'Cleo'}),
            );
          }
          await s.close(tester);
        },
      );
    }

    for (final (after, page) in [(50, 'still going'), (200, 'gone')]) {
      testWidgets('by the first of two quick taps: the second, $after ms after '
          'it, the page $page, does nothing to the screen under it', (
        tester,
      ) async {
        _phone(tester, const Size(360, 640));
        final s = await _game(tester, recordedMe('me_voting_picked'));
        await _open(tester);
        final at = tester.getCenter(_onPage);
        final was = s.http.requests.where((r) => r.method != 'GET').length;
        await pressAtLikeAFinger(tester, at);
        await _pass(tester, after);
        expect(_page, page == 'gone' ? findsNothing : findsOneWidget);
        await pressAtLikeAFinger(tester, at);
        await _pass(tester, 600);
        expect(_page, findsNothing);
        expect(_sheet, findsNothing);
        expect(s.http.requests.where((r) => r.method != 'GET').length, was);
        expect(s.screenOn(tester), AppScreen.vote);
        await s.close(tester);
      });
    }

    testWidgets('by a finger already down on Close as the slip comes', (
      tester,
    ) async {
      _phone(tester, const Size(360, 640));
      final s = await _game(tester, recordedMe('me_talk_ready'));
      await _open(tester);
      final finger = await tester.startGesture(tester.getCenter(_onPage));
      await tester.pump(const Duration(milliseconds: 40));
      final next = recordedMe('me_voting_unpicked');
      s
        ..answerMe(next)
        ..ws.addServerEvent(GameEvents.ownView(next));
      await tester.pump(const Duration(milliseconds: 40));
      await tester.pump(const Duration(milliseconds: 40));
      expect(_slip, findsOneWidget);
      await finger.up();
      await _pass(tester, 600);
      expect(_page, findsNothing);
      expect(s.screenOn(tester), AppScreen.vote);
      await s.close(tester);
    });

    testWidgets('a touch while the page goes out reaches nothing under it', (
      tester,
    ) async {
      _phone(tester, const Size(360, 640));
      final s = await _game(tester, recordedMe('me_choose_prompt_seer'));
      final cleo = tester.getCenter(find.text('Cleo').last);
      String said() => tester
          .widget<PrimaryButton>(find.byType(PrimaryButton).hitTestable())
          .label;
      final was = said();
      await _open(tester);
      await pressAtLikeAFinger(tester, tester.getCenter(_onPage));
      await tester.pump(const Duration(milliseconds: 20));
      expect(_page, findsOneWidget);
      await pressAtLikeAFinger(tester, cleo);
      await _pass(tester, 600);
      expect(_page, findsNothing);
      expect(said(), was);
      await s.close(tester);
    });

    testWidgets('by itself once the screen under it is no table\'s', (
      tester,
    ) async {
      _phone(tester, const Size(360, 640));
      final atTable = ValueNotifier(true);
      addTearDown(atTable.dispose);
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: skinTheme(skinsUnderTest.values.first),
            home: DressScope(
              dress: Dress.paper,
              child: GroundScope(
                ground: GroundKind.night,
                child: ValueListenableBuilder(
                  valueListenable: atTable,
                  builder: (_, there, _) => SettingsLayer(
                    atTable: there,
                    codePage: there
                        ? (_, onClose) => ShowCodePage(
                            code: 'ABCDEF',
                            link: null,
                            movingOn: false,
                            onClose: onClose,
                          )
                        : null,
                    child: const SizedBox.expand(),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await _open(tester);
      atTable.value = false;
      await _pass(tester, 600);
      expect(_page, findsNothing);
      expect(_sheet, findsNothing);
    });

    testWidgets('lands on the screen the phone has gone to meanwhile', (
      tester,
    ) async {
      final s = await _game(tester, recordedMe('me_talk_ready'));
      await _open(tester);
      await _moves(tester, s, recordedMe('me_voting_unpicked'));
      expect(_page, findsOneWidget);
      await pressLikeAFinger(tester, _onPage);
      await _pass(tester, 600);
      expect(_page, findsNothing);
      expect(s.screenOn(tester), AppScreen.vote);
      expect(find.text(VoteCopy.headline).hitTestable(), findsOneWidget);
      await s.close(tester);
    });
  });

  testWidgets('a screen reader hears the picture, the code, the slip once and '
      'Close, nothing under the page, and is back at the cog', (tester) async {
    final semantics = tester.ensureSemantics();
    final focused = <int>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockDecodedMessageHandler<Object?>(
      SystemChannels.accessibility,
      (message) async {
        if (message case {'type': 'focus', 'nodeId': final int id}) {
          focused.add(id);
        }
        return null;
      },
    );
    addTearDown(
      () => messenger.setMockDecodedMessageHandler<Object?>(
        SystemChannels.accessibility,
        null,
      ),
    );
    final me = recordedMe('me_talk_ready');
    final s = await _game(tester, me);
    await _open(tester);
    List<String> heard() => [
      for (final node in tester.semantics.simulatedAccessibilityTraversal())
        node.label,
    ];
    final code = me['lobby_code'] as String;
    // The title and the time first, as on the screen under it.
    expect(heard(), [
      TalkCopy.headline,
      '5:00',
      TableCopy.scan,
      code,
      RoleSheetCopy.close,
    ]);
    await _moves(tester, s, recordedMe('me_voting_unpicked'));
    expect(heard(), [
      VoteCopy.headline,
      '2:00',
      TableCopy.scan,
      code,
      SettingsCopy.movingOn,
      RoleSheetCopy.close,
    ]);
    expect(
      find.semantics.byLabel(SettingsCopy.movingOn).evaluate().single,
      isSemantics(isLiveRegion: true, isButton: true, hasTapAction: true),
    );
    focused.clear();
    tester.semantics.dismiss(find.semantics.byAction(SemanticsAction.dismiss));
    await _pass(tester, 600);
    expect(_page, findsNothing);
    expect(focused, [tester.getSemantics(_cog).id]);
    semantics.dispose();
    await s.close(tester);
  });

  testWidgets('left open for hours it asks the server nothing of its own, and '
      'no timer and no ticker of its own runs', (tester) async {
    Future<({int asked, int timers, int tickers})> hours({
      required bool open,
    }) async {
      final armed = <Timer>[];
      Timer kept(Timer timer) {
        armed.add(timer);
        return timer;
      }

      return runZoned(
        () async {
          final s = await _game(tester, recordedMe('me_talk_untimed'));
          if (open) {
            await _open(tester);
          } else {
            await _pass(tester, 1296);
          }
          await _pass(tester, 1000);
          final was = s.http.requests.length;
          final timers = armed.where((t) => t.isActive).length;
          final tickers = tester.binding.transientCallbackCount;
          await tester.pump(const Duration(hours: 3));
          final asked = s.http.requests.length - was;
          expect(_slip.hitTestable(), findsNothing);
          await s.close(tester);
          return (asked: asked, timers: timers, tickers: tickers);
        },
        zoneSpecification: ZoneSpecification(
          createTimer: (_, parent, zone, after, then) =>
              kept(parent.createTimer(zone, after, then)),
          createPeriodicTimer: (_, parent, zone, every, then) =>
              kept(parent.createPeriodicTimer(zone, every, then)),
        ),
      );
    }

    final alone = await hours(open: false);
    final page = await hours(open: true);
    expect(page.asked, lessThanOrEqualTo(alone.asked));
    expect(page.timers, lessThanOrEqualTo(alone.timers));
    expect(page.tickers, lessThanOrEqualTo(alone.tickers));
  });

  test('the picture\'s most is the drawing\'s', () {
    expect(Sizes.qrAcross, 300);
  });
}
