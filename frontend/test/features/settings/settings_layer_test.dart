import 'dart:ui' show SemanticsAction;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:midnight_village/core/router/back_policy.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/feel/haptics.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/primitives/art_picture.dart';
import 'package:midnight_village/design_system/primitives/clock_banner.dart';
import 'package:midnight_village/design_system/primitives/foot_row.dart';
import 'package:midnight_village/design_system/primitives/name_tag.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/primitives/screen_head.dart';
import 'package:midnight_village/design_system/primitives/setting_row.dart';
import 'package:midnight_village/design_system/primitives/square_foot.dart';
import 'package:midnight_village/design_system/skin/dress.dart';
import 'package:midnight_village/design_system/skin/ground.dart';
import 'package:midnight_village/design_system/skin/ground_scope.dart';
import 'package:midnight_village/design_system/skin/skin_theme.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/domain/screen_table.dart';
import 'package:midnight_village/features/game/presentation/end/end_night_foot.dart';
import 'package:midnight_village/features/settings/presentation/settings_layer.dart';
import 'package:midnight_village/features/settings/presentation/settings_opener.dart';
import 'package:midnight_village/features/settings/presentation/settings_sheet.dart';

import '../../helpers/finger.dart';
import '../../helpers/game_events.dart';
import '../../helpers/pump_skinned.dart';
import '../../helpers/sheet/sheet_data.dart' as sheet;
import '../../helpers/shell_setup.dart';
import '../../helpers/table_setup.dart';

// This phone's settings over the real screens, through the app's own routes:
// one cog at one place, a sheet that takes nothing from the screen under it,
// and every way out of it doing only that.

const _phones = [Size(360, 560), Size(411, 915)];

/// A tall status bar, and the height of a tag under it on 02.
const _statusBar = 48.0;
const _tag = 32.0;

final _cog = find.byType(SettingsOpener);
final _sheet = find.byType(SettingsSheet);
final _close = find.widgetWithText(PrimaryButton, RoleSheetCopy.close);

void _phone(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Future<void> _still(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> _press(WidgetTester tester, Finder what) async {
  await pressLikeAFinger(tester, what);
  await _still(tester);
}

Future<void> _back(WidgetTester tester) async {
  await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
    SystemChannels.navigation.name,
    SystemChannels.navigation.codec.encodeMethodCall(
      const MethodCall('popRoute'),
    ),
    (_) {},
  );
  await _still(tester);
}

/// A game's screen, on a phone past its first game.
Future<ShellSetup> _game(
  WidgetTester tester,
  String sample, {
  double textScale = 1,
}) async {
  final s = await ShellSetup.pump(
    tester,
    recordedMe(sample),
    learned: {...Cue.values},
    textScale: textScale,
    appRoutes: true,
    before: (s) => s.answerNightResultsSeen(),
  );
  await s.settle(tester);
  return s;
}

const _games = <String, AppScreen>{
  'me_look_stage': AppScreen.yourCard,
  'me_choose_prompt_seer': AppScreen.nightBoard,
  'me_talk_results_seen': AppScreen.talk,
  'me_voting_picked': AppScreen.vote,
  'me_results': AppScreen.end,
};

/// The big buttons a finger reaches.
List<Rect> _buttons(WidgetTester tester) => [
  for (final e in find.byType(PrimaryButton).hitTestable().evaluate())
    tester.getRect(find.byWidget(e.widget)),
];

/// Every word in sight but the clock's.
List<String?> _words(WidgetTester tester) => [
  for (final e in find.byType(Text).hitTestable().evaluate())
    if (e.findAncestorWidgetOfExactType<ClockBanner>() == null)
      (e.widget as Text).data,
];

void _cogStandsClear(WidgetTester tester, Size phone, String on) {
  final cog = tester.getRect(_cog);
  final side = (phone.width - phone.width.clamp(0, 440)) / 2;
  expect(cog.size.shortestSide, greaterThanOrEqualTo(48), reason: on);
  expect(cog.left, side + Space.sm, reason: on);
  expect(cog.bottom, phone.height - Space.xl, reason: on);
  for (final button in _buttons(tester)) {
    if (button.top > cog.bottom || button.bottom < cog.top) continue;
    expect(button.left - cog.right, greaterThanOrEqualTo(15.9), reason: on);
    expect(button.center.dx, closeTo(phone.width / 2, 0.1), reason: on);
  }
  for (final scrap in find.byType(NightScrap).hitTestable().evaluate()) {
    final what = tester.getRect(find.byWidget(scrap.widget));
    expect(what.overlaps(cog), isFalse, reason: '$on: What happened');
  }
  final leave = find.text(CommonCopy.leave).hitTestable();
  if (leave.evaluate().isEmpty) return;
  final word = tester.getRect(leave);
  expect(word.overlaps(cog.inflate(Space.lg)), isFalse, reason: '$on: Leave');
}

void main() {
  for (final phone in _phones) {
    for (final scale in [1.0, 2.0]) {
      final at = '${phone.width.toInt()}x${phone.height.toInt()} at x$scale';

      testWidgets('the cog is at one place on 01 and 02, clear of all beside '
          'it, $at', (tester) async {
        _phone(tester, phone);
        var s = await TableSetup.pump(tester, textScale: scale);
        _cogStandsClear(tester, phone, '01');
        await s.close(tester);
        for (final who in ['Ana', 'Ben']) {
          s = await TableSetup.pump(
            tester,
            lobby: v2Lobby('detail_auto_deck_5'),
            viewer: who,
            textScale: scale,
          );
          _cogStandsClear(tester, phone, '02 $who');
          final leave = find.text(CommonCopy.leave).hitTestable();
          final word = tester.getRect(leave);
          expect(word.left, greaterThan(phone.width / 2), reason: who);
          final art = find.descendant(
            of: _cog,
            matching: find.byType(ArtPicture),
          );
          expect(
            phone.width - word.right,
            closeTo(tester.getRect(art).left, 0.6),
            reason: 'Leave as far from the side as the cog, $who',
          );
          expect(word.bottom, greaterThan(tester.getRect(_cog).top));
          for (final button in _buttons(tester)) {
            expect(word.overlaps(button), isFalse, reason: 'Leave, $who');
          }
          await _press(tester, _cog);
          expect(leave, findsNothing, reason: 'away while it is open, $who');
          for (final head in find.byType(ScreenHead).evaluate()) {
            final title = tester.getRect(find.byWidget(head.widget));
            expect(
              tester.getRect(_sheet).top,
              greaterThanOrEqualTo(title.bottom),
              reason: "the guest's title stays in sight",
            );
          }
          await s.close(tester);
        }
      });

      for (final MapEntry(key: sample, value: screen) in _games.entries) {
        testWidgets('${screen.number}: the cog clear of the button, the open '
            'sheet under the title and over the foot, $at', (tester) async {
          _phone(tester, phone);
          final s = await _game(tester, sample, textScale: scale);
          expect(s.screenOn(tester), screen);
          _cogStandsClear(tester, phone, screen.number);

          final cog = tester.getRect(_cog);
          final own = _buttons(tester).single;
          await _press(tester, _cog);
          expect(_sheet, findsOneWidget);
          expect(tester.getRect(_cog), cog, reason: 'the cog stays');
          final close = tester.getRect(_close);
          expect(_buttons(tester), [close], reason: 'one button, Close');
          expect(close.left - cog.right, greaterThanOrEqualTo(15.9));
          // The end board's foot ends lower on a low phone: its cards need it.
          // The others end at one of the kit's two edges, 4 px apart.
          // 04's stands over the names, and Close where they were.
          if (screen == AppScreen.yourCard) {
            expect(close.top, greaterThanOrEqualTo(own.bottom));
          } else if (screen != AppScreen.end) {
            const apart = Space.screenBottom - SquareFoot.edge;
            expect(close.bottom - own.bottom, inInclusiveRange(-0.1, apart));
          }
          expect(
            find.text(CommonCopy.leave).hitTestable(),
            findsNothing,
            reason: 'Leave is away, not merely dead',
          );
          final paper = tester.getRect(_sheet);
          expect(paper.bottom, lessThan(close.top));
          expect(paper.bottom, lessThan(cog.top));
          final heads = find.byType(ScreenHead);
          expect(heads, findsWidgets, reason: 'its title is marked');
          for (final head in heads.evaluate()) {
            final title = tester.getRect(find.byWidget(head.widget));
            expect(paper.top, greaterThanOrEqualTo(title.bottom));
            final dark = tester.getRect(find.byType(BoardDim)).top;
            expect(
              dark - title.bottom,
              inInclusiveRange(-0.1, 1),
              reason: 'nothing under the title stays lit',
            );
          }
          expect(BoardDim.under, lessThanOrEqualTo(8));
          await s.close(tester);
        });
      }
    }
  }

  for (final phone in _phones) {
    testWidgets('04 with ten long names: all of them under the button, whole, '
        'clear of the cog, ${phone.width.toInt()}', (tester) async {
      _phone(tester, phone);
      final s = await ShellSetup.pump(
        tester,
        sheet.tenLong(recordedMe('me_look_stage')),
        learned: {...Cue.values},
        appRoutes: true,
      );
      await s.settle(tester);
      final button = _buttons(tester).single;
      final cog = tester.getRect(_cog);
      final names = find.byType(NameTag);
      expect(names, findsNWidgets(10));
      for (final name in tester.widgetList(names).toList()) {
        final found = find.byWidget(name);
        // On a low phone they scroll beside the cog, never behind it.
        await tester.ensureVisible(found);
        await tester.pump();
        expect(found.hitTestable(), findsOneWidget);
        final tag = tester.getRect(found);
        expect((Offset.zero & phone).intersect(tag), tag);
        expect(tag.top, greaterThanOrEqualTo(button.bottom));
        expect(tag.left, greaterThanOrEqualTo(cog.right));
      }
      await s.close(tester);
    });
  }

  testWidgets("the end board's rows over its foot are away while it is open, "
      'and back after', (tester) async {
    _phone(tester, _phones.first);
    final s = await _game(tester, 'me_results');
    final rows = find.text(EndCopy.whatHappened).hitTestable();
    expect(rows, findsOneWidget);
    await _press(tester, _cog);
    expect(rows, findsNothing);
    await _press(tester, _close);
    expect(rows, findsOneWidget);
    await s.close(tester);
  });

  // The strip right under 02's status bar is kept for a small tag.
  for (final phone in _phones) {
    for (final scale in [1.0, 2.0]) {
      testWidgets('02: the sheet with every row leaves the strip at the top '
          'free, ${phone.width.toInt()} at x$scale', (tester) async {
        _phone(tester, phone);
        for (final who in ['Ana', 'Ben']) {
          final s = await TableSetup.pump(
            tester,
            lobby: v2Lobby('detail_auto_deck_5'),
            viewer: who,
            textScale: scale,
            androidWeb: true,
          );
          await _press(tester, _cog);
          expect(find.byType(SettingRow), findsNWidgets(4));
          expect(
            tester.getRect(_sheet).top,
            greaterThanOrEqualTo(_statusBar + _tag + Space.sm),
            reason: who,
          );
          await s.close(tester);
        }
      });
    }
  }

  for (final (screen, sample, felt) in [
    ('08', 'me_talk_results_seen', ['HapticFeedbackType.lightImpact']),
    ('04', 'me_look_stage', <String>[]),
    ('06', 'me_choose_prompt_seer', <String>[]),
  ]) {
    testWidgets(
      '$screen: "Vibration" turned off is still, turned on '
      '${felt.isEmpty ? 'is still too, at night' : 'gives one light sample'}',
      (tester) async {
        _phone(tester, _phones.first);
        final buzzes = <Object?>[];
        final messenger = tester.binding.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(SystemChannels.platform, (
          call,
        ) async {
          if (call.method == 'HapticFeedback.vibrate') {
            buzzes.add(call.arguments);
          }
          return null;
        });
        addTearDown(
          () =>
              messenger.setMockMethodCallHandler(SystemChannels.platform, null),
        );
        final s = await _game(tester, sample);
        await _press(tester, _cog);
        buzzes.clear();
        final row = find.text(SettingsCopy.vibration);
        await _press(tester, row);
        expect(Haptics.on, isFalse);
        expect(buzzes, isEmpty);
        await _press(tester, row);
        expect(Haptics.on, isTrue);
        expect(buzzes, felt);
        await s.close(tester);
      },
    );
  }

  final ways = <String, Future<void> Function(WidgetTester)>{
    'Close': (tester) => _press(tester, _close),
    'the cog': (tester) => _press(tester, _cog),
    'a touch beside it': (tester) async {
      await pressAtLikeAFinger(
        tester,
        tester.getRect(_sheet).topCenter - const Offset(0, 40),
      );
      await _still(tester);
    },
    'Back': _back,
  };
  for (final MapEntry(key: way, value: close) in ways.entries) {
    testWidgets('$way closes it and does nothing else: the pick on 09 stays, '
        'nothing is sent', (tester) async {
      _phone(tester, _phones.first);
      final s = await _game(tester, 'me_voting_picked');
      final before = _words(tester);
      int sent() => s.http.requests.where((r) => r.method != 'GET').length;
      final was = sent();

      await _press(tester, _cog);
      expect(_sheet, findsOneWidget);
      await close(tester);

      expect(_sheet, findsNothing);
      expect(_close, findsNothing);
      expect(sent(), was);
      expect(s.screenOn(tester), AppScreen.vote);
      expect(_words(tester), before);
      expect(_buttons(tester), hasLength(1), reason: "the vote's own again");
      await s.close(tester);
    });
  }

  testWidgets('a touch on the bare paper of the sheet leaves it open', (
    tester,
  ) async {
    _phone(tester, _phones.first);
    final s = await _game(tester, 'me_talk_results_seen');
    await _press(tester, _cog);
    await pressAtLikeAFinger(
      tester,
      tester.getRect(_sheet).topLeft + const Offset(4, 4),
    );
    await _still(tester);
    expect(_sheet, findsOneWidget);
    await s.close(tester);
  });

  testWidgets('a card picked on the night board and not confirmed is still '
      'picked', (tester) async {
    _phone(tester, _phones.first);
    final s = await _game(tester, 'me_choose_prompt_seer');
    await _press(tester, find.text('Cleo').last);
    final see = find.text(NightCopy.see.fill({'cards': 'Cleo'}));
    expect(see.hitTestable(), findsOneWidget);
    await _press(tester, _cog);
    expect(see.hitTestable(), findsNothing);
    await _press(tester, _close);
    expect(see.hitTestable(), findsOneWidget);
    await s.close(tester);
  });

  testWidgets('01: a typed name is still there', (tester) async {
    _phone(tester, _phones.first);
    final s = await TableSetup.pump(tester);
    await tester.enterText(find.byType(TextField).first, 'Rosalind');
    await _still(tester);
    await _press(tester, _cog);
    expect(_sheet, findsOneWidget);
    await _press(tester, _close);
    expect(find.text('Rosalind'), findsOneWidget);
    await s.close(tester);
  });

  testWidgets('the stage changes while it is open: the sheet stays over the '
      'new screen, and Back closes the sheet', (tester) async {
    _phone(tester, _phones.first);
    final s = await _game(tester, 'me_talk_ready');
    await _press(tester, _cog);
    s.answerMe(recordedMe('me_voting_picked'));
    s.ws.addServerEvent(GameEvents.phaseChange(phase: 'voting'));
    await _still(tester);
    expect(s.screenOn(tester), AppScreen.vote);
    expect(_sheet, findsOneWidget);
    expect(_buttons(tester), [tester.getRect(_close)]);
    await _back(tester);
    expect(_sheet, findsNothing);
    expect(s.screenOn(tester), AppScreen.vote);
    await s.close(tester);
  });

  testWidgets('a screen that arrives under it with its own answer to Back '
      'waits: the first Back closes the sheet, the next is the screen\'s', (
    tester,
  ) async {
    _phone(tester, _phones.first);
    var asked = 0;
    final arrived = ValueNotifier(false);
    addTearDown(arrived.dispose);
    await tester.pumpWidget(
      _alone(
        BackPolicy(
          rule: BackRule.staysPut,
          place: 'test',
          child: SettingsLayer(
            atTable: false,
            child: ValueListenableBuilder(
              valueListenable: arrived,
              builder: (_, there, _) => there
                  ? BackHandler(
                      open: true,
                      onBack: () => asked++,
                      child: const SizedBox.expand(),
                    )
                  : const SizedBox.expand(),
            ),
          ),
        ),
      ),
    );
    await _press(tester, _cog);
    arrived.value = true;
    await _still(tester);
    await _back(tester);
    expect(_sheet, findsNothing);
    expect(asked, 0);
    await _back(tester);
    expect(asked, 1);
  });

  testWidgets('a screen reader hears "Settings", stays in the sheet, can '
      'dismiss it, and is back at the cog', (tester) async {
    _phone(tester, _phones.first);
    final semantics = tester.ensureSemantics();
    final focused = <int>[];
    tester.binding.defaultBinaryMessenger.setMockDecodedMessageHandler<Object?>(
      SystemChannels.accessibility,
      (message) async {
        if (message case {'type': 'focus', 'nodeId': final int id}) {
          focused.add(id);
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger
          .setMockDecodedMessageHandler<Object?>(
            SystemChannels.accessibility,
            null,
          ),
    );
    final s = await _game(tester, 'me_results');
    expect(find.semantics.byLabel(SettingsCopy.spoken), findsOne);
    expect(find.semantics.byLabel(CommonCopy.leave), findsOne);

    tester.semantics.tap(find.semantics.byLabel(SettingsCopy.spoken));
    await _still(tester);
    expect(_sheet, findsOneWidget);
    expect(find.semantics.byLabel(CommonCopy.leave), findsNothing);
    expect(find.semantics.byLabel(EndCopy.playAgain), findsNothing);
    expect(find.semantics.byLabel(SettingsCopy.lessMovement), findsOne);
    expect(find.semantics.byLabel(RoleSheetCopy.close), findsOne);

    tester.semantics.dismiss(find.semantics.byAction(SemanticsAction.dismiss));
    await _still(tester);
    expect(_sheet, findsNothing);
    expect(find.semantics.byLabel(CommonCopy.leave), findsOne);
    expect(focused, [tester.getSemantics(_cog).id]);
    semantics.dispose();
    await s.close(tester);
  });

  testWidgets('more rows than fit scroll, the last in sight cut through its '
      'middle; as few as fit do not', (tester) async {
    _phone(tester, _phones.first);
    Future<double> shown(int count) async {
      await tester.pumpWidget(
        _alone(
          Align(
            alignment: Alignment.topCenter,
            child: SettingsSheet(
              room: 340,
              rows: [
                for (var i = 0; i < count; i++)
                  SettingRow(
                    label: SettingsCopy.vibration,
                    onTap: () {},
                    control: (_) => const PaperSwitch(on: true),
                  ),
              ],
            ),
          ),
        ),
      );
      await tester.pump();
      return tester.getSize(find.byType(SingleChildScrollView)).height / 50;
    }

    expect(await shown(3), 3);
    expect(await shown(9), 6.5);
    await tester.drag(
      find.byType(SingleChildScrollView),
      const Offset(0, -400),
    );
    await tester.pump();
    final last = tester.getRect(find.byType(SettingRow).last);
    expect(
      last.bottom,
      closeTo(tester.getRect(find.byType(SingleChildScrollView)).bottom, 0.1),
    );
  });

  testWidgets('"Get" is there only where the app is offered, and opens it', (
    tester,
  ) async {
    _phone(tester, _phones.first);
    var s = await TableSetup.pump(tester);
    await _press(tester, _cog);
    expect(find.text(SettingsCopy.androidApp), findsNothing);
    await s.close(tester);

    s = await TableSetup.pump(tester, androidWeb: true);
    await _press(tester, _cog);
    await _press(tester, find.text(SettingsCopy.androidApp));
    expect(s.appDownloads, 1);
    expect(_sheet, findsOneWidget);
    await s.close(tester);
  });

  test('the foot leaves the corner free on every phone', () {
    for (final width in [320.0, 360.0, 411.0, 440.0]) {
      final gap = width * (1 - FootRow.share) / 2 - FootRow.edge - 48;
      if (width >= 360) expect(gap, greaterThanOrEqualTo(15.9));
      expect(gap, greaterThan(0));
    }
  });
}

/// [child] in the app's look, with nothing of the app under it.
Widget _alone(Widget child) => ProviderScope(
  child: MaterialApp(
    theme: skinTheme(skinsUnderTest.values.first),
    home: DressScope(
      dress: Dress.paper,
      child: GroundScope(ground: GroundKind.night, child: child),
    ),
  ),
);
