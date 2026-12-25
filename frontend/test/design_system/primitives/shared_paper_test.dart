import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/night/night_board.dart';
import 'package:midnight_village/design_system/primitives/deckle.dart';
import 'package:midnight_village/design_system/primitives/torn_paper.dart';
import 'package:midnight_village/features/game/presentation/shell/your_card_screen.dart';

import '../../helpers/shell_setup.dart';
import '../../helpers/sheet/sheet_data.dart' as sheet;

// Speed, held as counts, never as times: the same paper at the same place is
// drawn once, whoever shows it (`TornPaper`).

const _edge = BorderSide(color: Color(0xFF6E5F4A), width: 1.2);
const _shape = DeckleBorder(seed: 5, grain: true, side: _edge);
const _shadow = BoxShadow(color: Color(0xFF1B1626), offset: Offset(1, 4));
const _paper = TornPaper(
  color: Color(0xFFE9DFC8),
  shadows: [_shadow],
  shape: _shape,
);

Widget _box(Decoration paper, {Key? key}) => DecoratedBox(
  key: key,
  decoration: paper,
  child: const SizedBox(width: 120, height: 44),
);

/// [papers] each on a layer of its own, so each lies at the same rect there.
Widget _layers(List<Decoration> papers) => Directionality(
  textDirection: TextDirection.ltr,
  child: Column(
    children: [for (final p in papers) RepaintBoundary(child: _box(p))],
  ),
);

void main() {
  testWidgets('own card to the night board, ten players: no paper is drawn '
      'that is held already', (tester) async {
    tester.view
      ..physicalSize = const Size(1080, 2400)
      ..devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    final s = await ShellSetup.pump(
      tester,
      sheet.tenLong(recordedMe('me_look_ready')),
    );
    await s.settle(tester);
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(YourCardScreen), findsOneWidget);

    final before = TornPaper.drawnCount;
    var most = 0;
    s
      ..answerMe(sheet.tenLong(recordedMe('me_choose_prompt_seer')))
      ..resume();
    for (var at = 0; at < 6000; at += 16) {
      await tester.pump(const Duration(milliseconds: 16));
      if (TornPaper.kept.length > most) most = TornPaper.kept.length;
    }
    expect(find.byType(NightBoard), findsOneWidget);
    final drawn = TornPaper.drawnCount - before;
    expect(drawn, lessThanOrEqualTo(_mostDrawn));
    expect(most, lessThanOrEqualTo(_mostHeld));
    await s.close(tester);
    expect(TornPaper.kept, isEmpty);
  });

  testWidgets('the same paper on two layers is one drawing, freed with the '
      'last of them', (tester) async {
    final drawn = TornPaper.drawnCount;
    await tester.pumpWidget(_layers([_paper, _paper]));
    expect(TornPaper.drawnCount, drawn + 1);
    final picture = TornPaper.kept.single;

    await tester.pumpWidget(_layers([_paper]));
    expect(TornPaper.kept, {picture});
    expect(picture.debugDisposed, isFalse);

    await tester.pumpWidget(const SizedBox());
    expect(TornPaper.kept, isEmpty);
    expect(picture.debugDisposed, isTrue);
  });

  testWidgets('a paper of another colour, shadow, edge or size is another '
      'drawing', (tester) async {
    const others = [
      TornPaper(color: Color(0xFF9FB4C8), shadows: [_shadow], shape: _shape),
      TornPaper(color: Color(0xFFE9DFC8), shape: _shape),
      TornPaper(
        color: Color(0xFFE9DFC8),
        shadows: [_shadow],
        shape: DeckleBorder(seed: 6, grain: true, side: _edge),
      ),
    ];
    await tester.pumpWidget(_layers([_paper, ...others]));
    expect(TornPaper.kept, hasLength(4));

    final painter = _paper.createBoxPainter(() {});
    addTearDown(painter.dispose);
    final recorder = ui.PictureRecorder();
    painter.paint(
      Canvas(recorder),
      Offset.zero,
      const ImageConfiguration(size: Size(120, 45)),
    );
    recorder.endRecording().dispose();
    expect(TornPaper.kept, hasLength(5));
  });

  testWidgets('a box that moves in the tree, or that another takes the place '
      'of, is not drawn again', (tester) async {
    final key = GlobalKey();
    Widget at(Widget Function(Widget) round) => Center(
      child: round(RepaintBoundary(child: _box(_paper, key: key))),
    );
    await tester.pumpWidget(at((box) => box));
    final drawn = TornPaper.drawnCount;
    final picture = TornPaper.kept.single;

    await tester.pumpWidget(at((box) => SizedBox(child: box)));
    await tester.pumpWidget(
      Center(child: RepaintBoundary(child: _box(_paper))),
    );
    expect(TornPaper.drawnCount, drawn);
    expect(TornPaper.kept, {picture});
  });
}

/// Measured 2026-12: 49 drawn (58 when each box drew its own) and at most 63
/// held at once, both screens on the tree; 50 once the board lies still.
const _mostDrawn = 52;
const _mostHeld = 80;
