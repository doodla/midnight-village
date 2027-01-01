import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/feel/part_mark.dart';
import 'package:midnight_village/design_system/feel/phase_change.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/night/night_board.dart';
import 'package:midnight_village/design_system/primitives/art_picture.dart';
import 'package:midnight_village/design_system/primitives/clock_banner.dart';
import 'package:midnight_village/design_system/primitives/hanging_lantern.dart';
import 'package:midnight_village/design_system/primitives/sky_stage.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_screen.dart';
import 'package:midnight_village/features/game/presentation/shell/waits.dart';
import 'package:midnight_village/features/game/presentation/shell/your_card_screen.dart';
import 'package:midnight_village/features/lobby/presentation/at_table_screen.dart';

import '../../../helpers/contract/server_json.dart' show serverMyTable;
import '../../../helpers/shell_setup.dart';

// 04's data late past the nightfall lands on the waiting frame: the village
// and the title stay, the wait's lantern folds away as the card stands from
// the frame the data lands on; no frame changes it all.

const _ms = Duration(milliseconds: 1);

Future<ShellSetup> _atTable(
  WidgetTester tester, {
  Size phone = const Size(390, 844),
  bool hears = true,
}) async {
  tester.view.physicalSize = phone;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final s = await ShellSetup.pump(
    tester,
    recordedMe('me_look_stage'),
    learned: const {Cue.hold},
  );
  await s.settle(tester);
  final code = s.me['lobby_code'] as String;
  s.answerLobby(code);
  s.answerTable(
    serverMyTable(code: code, isHost: true, gameId: s.gameId, phase: 'results'),
  );
  s.resume();
  await s.settle(tester);
  await s.settle(tester);
  expect(find.byType(AtTableScreen), findsOneWidget);
  if (hears) s.hearsTheDeal(tester);
  return s;
}

RenderPartedScreen? _parted(Finder screen) {
  final found = screen.evaluate();
  if (found.isEmpty) return null;
  RenderObject? at = found.first.renderObject;
  while (at != null && at is! RenderPartedScreen) {
    at = at.parent;
  }
  return at as RenderPartedScreen?;
}

/// How much of [screen]'s body (the village, under its parts) was drawn at
/// the last paint: 0, not at all.
double _body(Finder screen) =>
    [
      for (final (name, _, ink) in _parted(screen)!.drawnParts)
        if (name == ScreenPart.body) ink,
    ].firstOrNull ??
    0;

/// How much of the friends' houses the sky draws: the one that shows most.
double _houses(WidgetTester tester) => tester
    .widgetList<ArtPicture>(
      find.descendant(
        of: find.byType(SkyStage),
        matching: find.byWidgetPredicate(
          (w) => w is ArtPicture && w.image.path.contains('/village/house_'),
        ),
      ),
    )
    .map((house) => house.opacity?.value ?? 1)
    .reduce(math.max);

/// How each part [screen] marks looks now at its centre, by name.
Map<Object, PartLook> _looks(Finder screen) {
  final parted = _parted(screen);
  if (parted == null) return {};
  final found = screen.evaluate();
  final looks = <Object, PartLook>{};
  void visit(RenderObject node) {
    if (node is RenderPartMark && node.hasSize) {
      final centre = parted.globalToLocal(
        node.localToGlobal(node.size.center(Offset.zero)),
      );
      looks.putIfAbsent(node.name, () => parted.lookAt(centre));
    }
    node.visitChildren(visit);
  }

  found.first.renderObject!.visitChildren(visit);
  return looks;
}

/// The wait's lantern, its cord from the edge it hangs from: where it rests
/// ([rest]), where it is drawn now (its part folded toward the part's own
/// bottom edge; null: not drawn), and how far it and its banner stand (null:
/// it hangs from the top of the screen).
({Rect rest, Rect? drawn, double stands, double? banner}) _lantern(
  WidgetTester tester,
  Finder wait,
) {
  final found = find.descendant(
    of: wait,
    matching: find.byType(HangingLantern),
  );
  final box = tester.getRect(found);
  final rest = Rect.fromLTRB(
    box.left,
    box.top - HangingLantern.reachOf(found.evaluate().single),
    box.right,
    box.bottom,
  );
  RenderObject? part = tester.renderObject(found);
  while (part is! RenderPartMark) {
    part = part!.parent;
  }
  final hinge = part.localToGlobal(Offset(0, part.size.height)).dy;
  final parted = _parted(wait)!;
  double standing(PartLook look) => look.alpha > 0 ? look.height : 0;
  final stands = standing(parted.lookAt(box.center));
  double at(double y) => hinge - (hinge - y) * stands;
  return (
    rest: rest,
    drawn: stands < 1e-3
        ? null
        : Rect.fromLTRB(rest.left, at(rest.top), rest.right, at(rest.bottom)),
    stands: stands,
    // Drawn once while a change holds it still: on the screen that arrives.
    banner: wait.evaluate().single.widget is GameWait
        ? null
        : [
            for (final screen in [wait, find.byType(YourCardScreen)])
              if (_parted(screen) case final parted?)
                standing(
                  parted.lookAt(
                    tester
                        .getRect(
                          find.descendant(
                            of: screen,
                            matching: find.byType(ClockBanner),
                          ),
                        )
                        .center,
                  ),
                ),
          ].reduce(math.max),
  );
}

/// The lantern folds and stands where it hangs, and never without the banner
/// it hangs from. Whether it was drawn.
bool _hangsInPlace(WidgetTester tester, String when, {Type wait = CardWait}) {
  final (:rest, :drawn, :stands, :banner) = _lantern(tester, find.byType(wait));
  if (drawn == null) return false;
  expect(drawn.top, greaterThanOrEqualTo(rest.top - 0.5), reason: when);
  expect(drawn.bottom, lessThanOrEqualTo(rest.bottom + 0.5), reason: when);
  if (banner != null) {
    expect(banner, greaterThanOrEqualTo(stands - 1e-6), reason: when);
  }
  return true;
}

void main() {
  for (final phone in const [Size(412, 915), Size(360, 640)]) {
    testWidgets('the wait\'s lantern stands at the nightfall and folds as the '
        'card lands where it hangs, never before its banner, at '
        '${phone.width.toInt()} x ${phone.height.toInt()}', (tester) async {
      final s = await _atTable(tester, phone: phone);
      final held = s.http.hold(
        method: 'GET',
        path: '/onuw/games/${s.gameId}/me/',
      );
      s
        ..answerMe(recordedMe('me_look_stage'))
        ..resume();
      for (var i = 0; i < 40 && find.byType(CardWait).evaluate().isEmpty; i++) {
        await tester.pump(_ms * 5);
      }
      var standing = 0;
      for (var at = 0; find.byType(SkyStage).evaluate().isNotEmpty; at += 16) {
        if (_hangsInPlace(tester, 'the nightfall at $at ms')) standing++;
        expect(at, lessThan(4000));
        await tester.pump(_ms * 16);
      }
      expect(
        standing,
        greaterThan(10),
        reason: 'the lantern was seen to stand',
      );
      await tester.pump(_ms * 300);
      expect(_hangsInPlace(tester, 'at rest'), isTrue);

      held.releaseAll();
      for (
        var i = 0;
        i < 50 && find.byType(YourCardScreen).evaluate().isEmpty;
        i++
      ) {
        await tester.pump(_ms);
      }
      var folding = 0;
      for (var at = 0; find.byType(CardWait).evaluate().isNotEmpty; at += 8) {
        if (_hangsInPlace(tester, 'the landing at $at ms')) {
          folding++;
          expect(
            _body(find.byType(YourCardScreen)),
            0,
            reason: '04\'s village covers the lantern at $at ms',
          );
        }
        expect(at, lessThan(1000));
        await tester.pump(_ms * 8);
      }
      expect(folding, greaterThan(5), reason: 'the lantern was seen to fold');
      await s.close(tester);
    });

    testWidgets('the game\'s wait, its game at the talk by now: the lantern '
        'folds where it hangs at the dawn, at '
        '${phone.width.toInt()} x ${phone.height.toInt()}', (tester) async {
      final s = await _atTable(tester, phone: phone, hears: false);
      s
        ..answerMe(recordedMe('me_choose_prompt_seer'))
        ..failMe()
        ..resume();
      for (var i = 0; i < 40 && find.byType(GameWait).evaluate().isEmpty; i++) {
        await tester.pump(_ms * 5);
      }
      await tester.pump(_ms * 600);
      s
        ..answerNightResultsSeen()
        ..answerMe(recordedMe('me_discussion_choose_seer'))
        ..resume();
      for (
        var i = 0;
        i < 50 && find.byType(TalkScreen).evaluate().isEmpty;
        i++
      ) {
        await tester.pump(_ms);
      }
      var folding = 0;
      for (var at = 0; find.byType(GameWait).evaluate().isNotEmpty; at += 8) {
        if (_hangsInPlace(tester, 'the dawn at $at ms', wait: GameWait)) {
          folding++;
        }
        expect(at, lessThan(4000));
        await tester.pump(_ms * 8);
      }
      expect(folding, greaterThan(5), reason: 'the lantern was seen to fold');
      await tester.pump(_ms * 4000);
      await s.close(tester);
    });
  }

  for (final (landing, answer, lands) in [
    (null, 'me_look_stage', CardWait),
    (1550, 'me_look_stage', YourCardScreen),
    (1700, 'me_look_stage', YourCardScreen),
    (1550, 'me_choose_prompt_seer', NightBoard),
    (1700, 'me_choose_prompt_seer', NightBoard),
  ]) {
    testWidgets('the friends\' houses go out as the wait\'s village rises, and '
        'never come back: ${landing == null ? 'no data yet' : '$lands at '
                  '$landing ms'}', (tester) async {
      final s = await _atTable(tester, phone: const Size(412, 915));
      final held = s.http.hold(
        method: 'GET',
        path: '/onuw/games/${s.gameId}/me/',
      );
      s
        ..answerMe(recordedMe(answer))
        ..resume();
      final wait = find.byType(CardWait);
      for (var i = 0; i < 40 && wait.evaluate().isEmpty; i++) {
        await tester.pump(_ms * 5);
      }
      var before = 1.0;
      var at = 0;
      for (; find.byType(SkyStage).evaluate().isNotEmpty; at += 10) {
        final houses = _houses(tester);
        if (at <= Motion.nightStand.inMilliseconds) {
          expect(houses, 1, reason: 'before the village rises, at $at');
        }
        expect(houses, lessThanOrEqualTo(before), reason: 'back at $at');
        before = houses;
        if (at >= (landing ?? at + 1)) held.releaseAll();
        if (wait.evaluate().isNotEmpty) {
          final village = _looks(wait)[ScreenPart.body]!;
          if (village.alpha > 0 && village.height >= 0.75) {
            expect(houses, 0, reason: 'two villages at $at');
          }
        }
        expect(at, lessThan(3000));
        await tester.pump(_ms * 10);
      }
      expect(at, greaterThan(2000), reason: 'the whole change was seen');
      expect(before, 0);
      expect(find.byType(lands), findsOneWidget);
      held.releaseAll();
      await s.close(tester);
    });
  }

  testWidgets('04\'s data past the nightfall: the card stands on the waiting '
      'frame from the frame it lands on, the wait folding away', (
    tester,
  ) async {
    final s = await _atTable(tester);
    final held = s.http.hold(
      method: 'GET',
      path: '/onuw/games/${s.gameId}/me/',
    );
    s
      ..answerMe(recordedMe('me_look_stage'))
      ..resume();
    for (var i = 0; i < 40 && find.byType(CardWait).evaluate().isEmpty; i++) {
      await tester.pump(_ms * 5);
    }
    await tester.pump(Motion.nightfall + _ms * 300);
    await tester.pump();
    expect(find.byType(SkyStage), findsNothing);
    expect(find.byType(CardWait), findsOneWidget);

    held.releaseAll();
    var ms = 0;
    while (find.byType(YourCardScreen).evaluate().isEmpty) {
      await tester.pump(_ms);
      expect(++ms, lessThan(50), reason: 'the data shows as it lands');
    }
    expect(find.byType(CardWait), findsOneWidget, reason: 'the wait stays');
    final first = _looks(find.byType(YourCardScreen));
    expect(first[ScreenPart.board]!.height, lessThan(0.5), reason: '$first');
    expect(first[ScreenPart.header]!.height, 1, reason: 'the title stays');
    expect(first[ScreenPart.header]!.alpha, 1, reason: 'the title stays');
    expect(first[ScreenPart.foot]!.height, lessThan(0.01));
    expect(_body(find.byType(CardWait)), 1, reason: 'the village');

    final title = tester.getRect(
      find.descendant(
        of: find.byType(CardWait),
        matching: find.byType(ClockBanner),
      ),
    );
    int? cardUp, waitGone;
    for (var at = 0; find.byType(CardWait).evaluate().isNotEmpty; at += 16) {
      final card = _looks(find.byType(YourCardScreen));
      final wait = _looks(find.byType(CardWait));
      if (card[ScreenPart.board]!.height >= 0.95) cardUp ??= at;
      expect(card[ScreenPart.header]!.height, 1, reason: 'the title at $at');
      expect(card[ScreenPart.header]!.alpha, 1, reason: 'the title at $at');
      expect(
        tester.getRect(
          find.descendant(
            of: find.byType(YourCardScreen),
            matching: find.byType(ClockBanner),
          ),
        ),
        title,
        reason: 'the title moved at $at',
      );
      if (wait[ScreenPart.board]!.height < 0.01) waitGone ??= at;
      expect(_body(find.byType(CardWait)), 1, reason: 'the village stays');
      if (at > Motion.fold.inMilliseconds + 16) {
        expect(_body(find.byType(YourCardScreen)), 1, reason: 'the village');
      }
      expect(at, lessThan(1000));
      await tester.pump(_ms * 16);
    }
    expect(cardUp, lessThanOrEqualTo(Motion.cardStand.inMilliseconds));
    expect(waitGone, lessThanOrEqualTo(Motion.cardStand.inMilliseconds));
    for (final look in _looks(find.byType(YourCardScreen)).values) {
      expect(look.height, 1);
      expect(look.alpha, 1);
    }
    await s.close(tester);
  });
}
