import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/feel/press_paint.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/design_system/primitives/clock_banner.dart';
import 'package:midnight_village/design_system/primitives/chips.dart';
import 'package:midnight_village/design_system/primitives/count_badge.dart';
import 'package:midnight_village/design_system/primitives/face_down_card.dart';
import 'package:midnight_village/design_system/primitives/player_row.dart';
import 'package:midnight_village/design_system/primitives/player_token.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/primitives/role_card.dart';
import 'package:midnight_village/design_system/primitives/screen_frame.dart';
import 'package:midnight_village/design_system/primitives/secondary_button.dart';
import 'package:midnight_village/design_system/skin/art_set.dart';
import 'package:midnight_village/design_system/skin/ground.dart';
import 'package:midnight_village/design_system/skin/skin_id.dart';
import 'package:midnight_village/design_system/skin/skin_theme.dart';

import '../../helpers/pump_skinned.dart';

// The primitives measured against the mocks' markup (docs/design/mocks/
// S*.dc.html), in Shadow paper, whose values are the mocks'.

final _skin = SkinId.fallback.skin;

Future<void> _pump(WidgetTester tester, Widget child, {GroundKind? ground}) {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  return pumpSkinned(
    tester,
    SizedBox(width: 342, child: child),
    ground: ground ?? GroundKind.night,
  );
}

/// The button's paper at rest (a finger presses it by paint: `PressDecoration`).
BoxDecoration _decoration(WidgetTester tester, Finder of) =>
    tester
            .widget<PressDecoration>(
              find.descendant(of: of, matching: find.byType(PressDecoration)),
            )
            .rest
        as BoxDecoration;

void main() {
  group('buttons: two sizes on the main screens, one in sheets', () {
    for (final (size, height, shadow) in [
      (ButtonSize.large, 50.0, 6.0), // S01, S04, S11
      (ButtonSize.regular, 48.0, 5.0), // S02, S03, S06 to S10
      (ButtonSize.compact, 48.0, 4.0), // S03b
    ]) {
      testWidgets('${size.name}: $height tall, a $shadow,$shadow shadow', (
        tester,
      ) async {
        await _pump(
          tester,
          Center(
            child: PrimaryButton(
              label: Words.forTest('Go'),
              onPressed: () {},
              size: size,
            ),
          ),
        );
        final button = find.byType(PrimaryButton);
        expect(tester.getSize(button).height, height);
        expect(
          _decoration(tester, button).boxShadow!.single.offset,
          Offset(shadow, shadow),
        );
        expect(
          tester.widget<Text>(find.text('Go')).style!.fontSize,
          size.label(_skin.typography).fontSize,
        );
      });
    }

    testWidgets('a secondary button is 48 tall, in a sheet too', (
      tester,
    ) async {
      await _pump(
        tester,
        Column(
          children: [
            SecondaryButton(label: Words.forTest('A'), onPressed: () {}),
            SecondaryButton(
              label: Words.forTest('B'),
              onPressed: () {},
              size: ButtonSize.compact,
            ),
          ],
        ),
      );
      final [a, b] = tester.widgetList(find.byType(SecondaryButton)).toList();
      expect(tester.getSize(find.byWidget(a)).height, 48);
      expect(tester.getSize(find.byWidget(b)).height, 48);
    });
  });

  group('player rows', () {
    for (final (size, height, token, gap, end) in [
      (PlayerRowSize.lobby, 38.0, 26.0, 10.0, 10.0), // S02
      (PlayerRowSize.compact, 48.0, 32.0, 12.0, 12.0), // S09 fallback
      (PlayerRowSize.large, 52.0, 38.0, 14.0, 16.0), // S09
    ]) {
      testWidgets(
        '${size.name}: $height tall, a $token token, $gap to the name, '
        '$end at the end',
        (tester) async {
          await _pump(
            tester,
            PlayerRow(token: TokenId.moth, name: 'Cleo', size: size),
            ground: GroundKind.day,
          );
          final row = tester.getRect(find.byType(PlayerRow));
          final tokenRect = tester.getRect(find.byType(PlayerToken));
          expect(row.height, height);
          expect(tokenRect.width, token);
          expect(tester.getRect(find.text('Cleo')).left - tokenRect.right, gap);
          // The name's column runs to the end padding.
          final words = find.descendant(
            of: find.byType(PlayerRow),
            matching: find.byType(Column),
          );
          expect(row.right - tester.getRect(words.first).right, end);
        },
      );
    }
  });

  testWidgets('a dropped member\'s token is dimmed to 0.4 in the idle ring', (
    tester,
  ) async {
    await _pump(
      tester,
      const PlayerToken(TokenId.crow, away: true),
      ground: GroundKind.day,
    );
    expect(tester.widget<Opacity>(find.byType(Opacity)).opacity, 0.4);
    final ring =
        tester
                .widget<Container>(
                  find.descendant(
                    of: find.byType(PlayerToken),
                    matching: find.byType(Container),
                  ),
                )
                .foregroundDecoration!
            as BoxDecoration;
    expect((ring.border! as Border).top.color, _skin.day.idle);
  });

  group('face-down cards', () {
    testWidgets('lie with a vertical shadow (0, 4), not a diagonal one', (
      tester,
    ) async {
      await _pump(tester, const Center(child: FaceDownCard()));
      expect(tester.getSize(find.byType(FaceDownCard)), const Size(78, 106));
      // Its paper at rest (a finger's press blends it toward a lower one).
      final card = tester.widget<PressDecoration>(
        find.descendant(
          of: find.byType(FaceDownCard),
          matching: find.byType(PressDecoration),
        ),
      );
      final shadows = (card.rest as BoxDecoration).boxShadow!;
      expect(shadows.last.offset, const Offset(0, 4));
      expect(shadows.last.blurRadius, 0, reason: 'the shadow stays hard');
      // The picked card's light is in the list, unlit, so it fades with the
      // pick (face_down_feel_test.dart).
      expect(shadows.length, 2);
      expect(shadows.first.color.a, 0);
      expect(shadows.first.blurRadius, 0, reason: 'nothing soft to paint');
    });

    testWidgets('shrink with their parent: four to a 320 phone', (
      tester,
    ) async {
      // A 320 phone's 272 between the gutters, four cards and three gaps.
      await _pump(
        tester,
        Center(
          child: SizedBox(
            width: 272,
            child: Row(
              spacing: Space.xs,
              children: [
                for (var i = 0; i < 4; i++)
                  const Expanded(child: FaceDownCard(owner: TokenId.key)),
              ],
            ),
          ),
        ),
      );
      final back = tester.getSize(
        find
            .descendant(
              of: find.byType(FaceDownCard).first,
              matching: find.byType(ClipRRect),
            )
            .first,
      );
      expect(back.width, closeTo((272 - 3 * Space.xs) / 4, 0.01));
      expect(back.height, closeTo(back.width * 106 / 78, 0.01));
      expect(tester.takeException(), isNull);
    });

    testWidgets('a picked card lifts 8 and takes the selection\'s outline; '
        'it shows nothing of what a pick will do', (tester) async {
      Future<(Offset, BoxDecoration)> card({required bool selected}) async {
        await _pump(tester, Center(child: FaceDownCard(selected: selected)));
        await tester.pumpAndSettle();
        final back = tester
            .widgetList<Container>(
              find.descendant(
                of: find.byType(FaceDownCard),
                matching: find.byType(Container),
              ),
            )
            .firstWhere((c) => c.foregroundDecoration is BoxDecoration);
        return (
          tester.getTopLeft(find.byType(ClipRRect).first),
          back.foregroundDecoration! as BoxDecoration,
        );
      }

      final (restAt, rest) = await card(selected: false);
      final (pickedAt, picked) = await card(selected: true);
      expect(restAt.dy - pickedAt.dy, Space.sm);
      expect((picked.border! as Border).top.color, _skin.night.selection);
      expect((rest.border! as Border).top.color, _skin.night.hairline);
      expect(find.byType(Icon), findsNothing);
    });
  });

  testWidgets('thumbnails keep their mock sizes: 30x40, 50x68', (tester) async {
    await _pump(
      tester,
      const Wrap(
        children: [
          RoleCard(role: RoleId.seer, size: RoleCardSize.thumbSmall),
          RoleCard(role: RoleId.seer, size: RoleCardSize.mini),
        ],
      ),
    );
    expect(
      tester
          .widgetList(find.byType(RoleCard))
          .map((card) => tester.getSize(find.byWidget(card))),
      [const Size(30, 40), const Size(50, 68)],
    );
  });

  testWidgets('a deck card\'s count is 24 tall, set at the 12 label floor', (
    tester,
  ) async {
    await _pump(
      tester,
      const Center(child: CountBadge(2, size: BadgeSize.large)),
    );
    expect(tester.getSize(find.byType(CountBadge)).height, 24);
    expect(tester.widget<Text>(find.text('2')).style!.fontSize, 12);
  });

  testWidgets('preset chips are 44 tall', (tester) async {
    await _pump(
      tester,
      PresetChip(label: 'Classic', selected: false, onTap: () {}),
    );
    expect(tester.getSize(find.byType(PresetChip)).height, 44);
  });

  testWidgets('the clock banner runs under the status bar with a thin line '
      'in the title\'s ink inside it and a 40 number', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(top: 47);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: skinTheme(_skin),
        home: ScreenFrame(
          ground: GroundKind.day,
          topSlot: const ClockBanner(
            title: 'Who dies today?',
            countdown: Countdown.held(18, share: 0.3),
          ),
          body: const Text('The board'),
        ),
      ),
    );
    final band = tester.getRect(find.byType(ClockBanner));
    expect(band.top, 0);
    expect(band.width, 390);
    expect(
      tester.getRect(find.text('18 s')).top,
      greaterThan(47),
      reason: 'the number clears the status bar',
    );
    expect(tester.widget<Text>(find.text('18 s')).style!.fontSize, 40);
    // The unit is set smaller than the hero-size number it follows.
    final figure = tester.widget<Text>(find.text('18 s')).textSpan!;
    final unit = (figure as TextSpan).children!.single as TextSpan;
    expect(unit.text, ' s');
    expect(unit.style!.fontSize, lessThan(40 / 2));
    final bar = tester.getRect(
      find.descendant(
        of: find.byType(ClockBanner),
        matching: find.descendant(
          of: find.byType(FractionallySizedBox),
          matching: find.byType(ColoredBox),
        ),
      ),
    );
    final track = tester.getRect(
      find
          .ancestor(
            of: find.byType(FractionallySizedBox),
            matching: find.byType(ColoredBox),
          )
          .first,
    );
    final lit = tester.widget<ColoredBox>(
      find.descendant(
        of: find.byType(FractionallySizedBox),
        matching: find.byType(ColoredBox),
      ),
    );
    expect(
      lit.color,
      tester.widget<Text>(find.text('Who dies today?')).style!.color,
      reason:
          'the share left is in the title\'s ink, never a colour of its own',
    );
    expect(bar.height, ClockBanner.barHeight);
    expect(bar.width, closeTo(track.width * 0.3, 0.01));
    expect(
      track.left,
      tester.getRect(find.text('Who dies today?')).left,
      reason: 'the line is set in like the title',
    );
    expect(
      track.bottom,
      lessThan(band.bottom),
      reason: 'the line is inside the banner, along its foot',
    );
    expect(tester.getRect(find.text('The board')).top, band.bottom + Space.lg);
  });
}
