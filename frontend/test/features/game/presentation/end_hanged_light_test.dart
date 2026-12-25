import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/primitives/board_pieces.dart';
import 'package:midnight_village/design_system/skin/dress.dart';
import 'package:midnight_village/design_system/skin/skin_id.dart';
import 'package:midnight_village/design_system/skin/skin_theme.dart';
import 'package:midnight_village/features/game/domain/end_board.dart';
import 'package:midnight_village/features/game/domain/end_board_metrics.dart';
import 'package:midnight_village/features/game/domain/end_reveal.dart';
import 'package:midnight_village/features/game/presentation/end/end_board_window.dart';
import 'package:midnight_village/features/game/presentation/end/end_cards.dart';
import 'package:midnight_village/features/game/presentation/end/end_light.dart';
import 'package:midnight_village/features/game/presentation/end/end_reveal.dart';

import '../../../helpers/end_board_pump.dart';
import '../../../helpers/end_tables.dart';
import '../../../helpers/frame_pixels.dart';

// The hanged stay in colour and in the light (docs/specs/frontend/end-board.md,
// sections 1 and 8), read off the drawn frame: a card's paper two pixels in
// from its edge, beside the portrait. On drawn tables (`end_tables.dart`).

const _phones = [Size(360, 780), Size(411, 891), Size(390, 844)];

EndBoardPlan _plan(WidgetTester tester) =>
    tester.widget<EndBoardWindow>(find.byType(EndBoardWindow)).plan;

void _screen(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Finder _card(EndCard c) => find.descendant(
  of: find.byWidgetPredicate((w) => w is EndCardView && w.card.id == c.id),
  matching: find.byType(BoardCard),
);

/// Where [c]'s bare paper is on the screen.
Offset _paperAt(WidgetTester tester, EndCard c) {
  final box = tester.renderObject<RenderBox>(_card(c));
  final out = Offset(2 - box.size.width / 2, 0);
  return box.localToGlobal(
    box.size.center(
      Offset(out.dx * math.cos(c.angle), out.dx * math.sin(c.angle)),
    ),
  );
}

int _light(int pixel) =>
    FramePixels.red(pixel) + FramePixels.green(pixel) + FramePixels.blue(pixel);

void main() {
  final parts = SkinId.fallback.skin.parts;

  for (final screen in _phones) {
    testWidgets('settled at ${screen.width.toInt()}x${screen.height.toInt()}: '
        'a hanged card has the whole paper of its side, a living loser is '
        'dimmed as before', (tester) async {
      _screen(tester, screen);
      var hanged = 0, losers = 0;
      for (var n = 3; n <= 10; n++) {
        for (final end in TableEnd.values) {
          final results = tableOf(n, seed: n, end: end, longNames: n.isEven);
          await pumpEndBoardOn(tester, results);
          final plan = _plan(tester);
          final frame = await FramePixels.of(tester);
          final window = tester.getRect(find.byType(EndBoardWindow));
          for (final c in plan.cards) {
            final at = _paperAt(tester, c);
            if (!window.deflate(EndMetrics.lip + 8).contains(at)) continue;
            final red = c.look.index >= EndCardLook.werewolfWon.index;
            final full = red ? parts.werewolfWonPaper : parts.winnerPaper;
            final pixel = frame.at(at.dx, at.dy);
            if (c.hanged) {
              hanged++;
              expect(
                pixel,
                full.toARGB32(),
                reason: '$n, ${end.name}: ${c.name}',
              );
            } else if (!c.won) {
              losers++;
              final card = tester.widget<BoardCard>(_card(c));
              expect(card.inLight, isFalse);
              expect(
                card.paper,
                red ? BoardPaper.werewolfLost : BoardPaper.loser,
              );
            }
          }
          await tester.pumpWidget(const SizedBox());
        }
      }
      expect(hanged, greaterThan(20));
      expect(losers, greaterThan(20));
    });
  }

  testWidgets('a hanged loser keeps a loser\'s size', (tester) async {
    _screen(tester, _phones.first);
    await pumpEndBoardOn(
      tester,
      tableOf(9, seed: 2, end: TableEnd.villageWrong),
    );
    final plan = _plan(tester);
    final hanged = plan.cards.singleWhere((c) => c.hanged);
    expect(hanged.won, isFalse);
    expect(hanged.portraitWidth, EndMetrics.loserPortrait);
  });

  testWidgets('the reveal: no back is lighter for being hanged, and the light '
      'at the end is the settled board\'s', (tester) async {
    for (final end in [TableEnd.villageWrong, TableEnd.tie, TableEnd.hunter]) {
      _screen(tester, const Size(390, 844));
      await pumpEndBoardOn(tester, tableOf(8, seed: 3, end: end));
      final plan = _plan(tester);
      _screen(tester, Size(plan.boardWidth, plan.boardHeight));
      final clock = AnimationController(
        vsync: tester,
        duration: const Duration(seconds: 1),
      );
      addTearDown(clock.dispose);
      final driver = EndRevealDriver(clock)..reveal = revealOf(plan);
      Future<FramePixels> drawn(Widget light, {EndRevealDriver? driver}) async {
        await tester.pumpWidget(
          Theme(
            data: skinTheme(SkinId.fallback.skin),
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: ColoredBox(
                color: Colors.white,
                child: DressScope(
                  dress: Dress.paper,
                  child: EndRevealScope(
                    driver: driver,
                    child: Align(
                      alignment: Alignment.topLeft,
                      child: SizedBox(
                        width: plan.boardWidth,
                        height: plan.boardHeight,
                        child: light,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        return FramePixels.of(tester);
      }

      int furthest(FramePixels a, FramePixels b) {
        var most = 0;
        final others = b.all.iterator;
        for (final p in a.all) {
          others.moveNext();
          most = math.max(most, (_light(p) - _light(others.current)).abs());
        }
        return most;
      }

      final whole = await drawn(
        BoardLight(
          size: Size(plan.boardWidth, plan.boardHeight),
          light: plan.light,
          pools: const [],
        ),
      );
      final start = await drawn(EndLight(plan: plan), driver: driver);
      expect(furthest(start, whole), 0, reason: end.name);
      // As dark as any back in every frame until its own card takes over.
      final reveal = driver.reveal!;
      final waited = <int>{};
      for (var i = 0; i <= 50; i++) {
        clock.value = i / 50;
        final waiting = [
          for (final id in reveal.dead)
            if (handOver(driver, id) == 0) plan.card(id),
        ];
        if (waiting.isEmpty) break;
        final now = await drawn(EndLight(plan: plan), driver: driver);
        for (final c in waiting) {
          waited.add(c.id);
          for (var x = c.rect.left; x < c.rect.right; x += 3) {
            for (var y = c.rect.top; y < c.rect.bottom; y += 3) {
              expect(
                (_light(now.at(x, y)) - _light(whole.at(x, y))).abs(),
                lessThan(4),
                reason: '${end.name}: ${c.name} at $x, $y, ${driver.now}',
              );
            }
          }
        }
      }
      expect(waited, reveal.dead.toSet());
      clock.value = 1;
      final over = await drawn(EndLight(plan: plan), driver: driver);
      final settled = await drawn(EndLight(plan: plan));
      expect(furthest(over, settled), lessThan(4), reason: end.name);
      expect(furthest(settled, whole), greaterThan(60), reason: end.name);
    }
  });

  testWidgets('half taken over, a card and the seal over its corner are one '
      'tone', (tester) async {
    _screen(tester, const Size(300, 400));
    const card = Rect.fromLTWH(100, 280, 90, 100);
    final seal = Rect.fromCircle(center: card.topRight, radius: 20);
    Future<FramePixels> drawn(double open) async {
      await tester.pumpWidget(
        Theme(
          data: skinTheme(SkinId.fallback.skin),
          child: ColoredBox(
            color: Colors.white,
            child: DressScope(
              dress: Dress.paper,
              child: BoardLight(
                size: const Size(300, 400),
                light: const Offset(150, 20),
                pools: const [],
                gaps: [(card: card, angle: 0, seal: seal, open: () => open)],
              ),
            ),
          ),
        ),
      );
      return FramePixels.of(tester);
    }

    final whole = await drawn(0);
    final half = await drawn(0.5);
    for (final at in [
      card.center,
      card.topRight + const Offset(-6, 6),
      card.topRight + const Offset(8, -8),
    ]) {
      final dark = 765 - _light(whole.at(at.dx, at.dy));
      expect(dark, greaterThan(40));
      expect(
        765 - _light(half.at(at.dx, at.dy)),
        closeTo(dark / 2, 4),
        reason: '$at',
      );
    }
  });

  testWidgets('no jump in tone as the raised card becomes the settled one', (
    tester,
  ) async {
    _screen(tester, const Size(390, 844));
    for (final (n, end) in [
      (5, TableEnd.villageWrong),
      (8, TableEnd.tie),
      (9, TableEnd.hunter),
      (10, TableEnd.werewolfHanged),
    ]) {
      await pumpEndBoardOn(tester, tableOf(n, seed: 1, end: end), reveal: true);
      final driver = tester
          .widget<EndRevealScope>(find.byType(EndRevealScope))
          .driver!;
      final reveal = driver.reveal!;
      final last = _plan(tester).card(reveal.dead.last);
      final drop = reveal.of(RevealBeat.drop, card: last.id)!;
      Future<int> tone() async {
        final at = _paperAt(tester, last);
        return _light((await FramePixels.of(tester)).at(at.dx, at.dy));
      }

      await tester.pump(drop.end - drop.length * 0.3);
      final tones = [await tone()];
      const frame = Duration(milliseconds: 17);
      while (driver.now < drop.end + frame * 3) {
        await tester.pump(frame);
        tones.add(await tone());
      }
      // As it lands: the tone it settles at, reached as the board's own
      // dimming lifts, no frame of it a jump, and nothing changes after.
      final landed = tones.lastIndexWhere((t) => t != tones.last) + 1;
      expect(tones.length - landed, greaterThanOrEqualTo(3));
      final red = last.look.index >= EndCardLook.werewolfWon.index;
      final full = red ? parts.werewolfWonPaper : parts.winnerPaper;
      expect(tones.last, _light(full.toARGB32()));
      for (var i = landed - 2; i <= landed; i++) {
        expect(
          (tones[i] - tones[i - 1]).abs(),
          lessThan(765 * 0.1),
          reason: '$n, ${end.name}: $tones',
        );
      }
      await tester.pumpWidget(const SizedBox());
    }
  });
}
