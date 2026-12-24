import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/primitives/deckle.dart';
import 'package:midnight_village/design_system/primitives/face_down_card.dart';
import 'package:midnight_village/design_system/primitives/name_tag.dart';
import 'package:midnight_village/design_system/primitives/torn_paper.dart';

import '../../../test_screens/shell_fixtures.dart';
import '../../helpers/paper_calls.dart';

// On the web a frame that moves anything draws every stroke of the screen
// again. Torn paper that stands still is one image there (`ReadyPapers`):
// these hold how much is still drawn as strokes, that a moving piece stays
// its image, and that images are few, bounded and gone with their piece.

const _paper = TornPaper(
  color: Color(0xFFE9DFC8),
  shadows: [
    BoxShadow(color: Color(0xFF1B1626), offset: Offset(1, 4)),
    BoxShadow(color: Color(0x801B1626), offset: Offset(2, 6), blurRadius: 3),
  ],
  shape: DeckleBorder(
    seed: 5,
    grain: true,
    side: BorderSide(color: Color(0xFF6E5F4A), width: 1.2),
  ),
);

Widget _tag({
  TornPaper paper = _paper,
  double width = 120,
  double left = 20.3,
  double turn = 0,
  String words = 'Ada',
}) => Directionality(
  textDirection: TextDirection.ltr,
  child: Stack(
    children: [
      Positioned(
        left: left,
        top: 40.7,
        child: Transform.rotate(
          angle: turn,
          child: DecoratedBox(
            decoration: paper,
            child: SizedBox(width: width, height: 44, child: Text(words)),
          ),
        ),
      ),
    ],
  ),
);

ui.Image get _only => ReadyPapers.images.single;

void main() {
  setUp(() => ReadyPapers.on = true);
  tearDown(() => ReadyPapers.on = false);

  testWidgets('the talk at ten, standing, is few strokes and few images', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(412, 915) * 2.625
      ..devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    await pumpTalkTenLong(tester);
    await untilReady(tester);
    final calls = callsOf(tester.binding.renderViews.first.child!);
    printOnFailure('$calls');
    expect(calls.pictures, 0, reason: 'a paper is still strokes');
    expect(calls.strokes, lessThanOrEqualTo(_talkStrokes));
    expect(calls.clips, lessThanOrEqualTo(_talkClips));
    expect(calls.images, lessThanOrEqualTo(_talkImages));
    for (final tag in find.byType(NameTag).evaluate()) {
      final own = callsOf(tag.renderObject!);
      expect(own.pictures, 0);
      expect(own.images, greaterThan(0));
    }
    expect(ReadyPapers.bytes, lessThan(ReadyPapers.most ~/ 2));
  });

  testWidgets('no frame makes more than a few, and none in the first', (
    tester,
  ) async {
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Wrap(
          children: [
            for (var i = 0; i < 30; i++)
              const DecoratedBox(
                decoration: _paper,
                child: SizedBox(width: 60, height: 30),
              ),
          ],
        ),
      ),
    );
    var was = ReadyPapers.madeCount;
    expect(ReadyPapers.images, isEmpty);
    while (ReadyPapers.waiting > 0) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(
        ReadyPapers.madeCount - was,
        lessThanOrEqualTo(ReadyPapers.perFrame),
      );
      was = ReadyPapers.madeCount;
    }
    expect(ReadyPapers.images, hasLength(30));
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isFalse, reason: 'it rests');
  });

  testWidgets('a moving tag stays its one image and is made anew once, at '
      'rest', (tester) async {
    await tester.pumpWidget(_tag());
    await untilReady(tester);
    final (image, drawn) = (_only, TornPaper.drawnCount);
    for (var i = 1; i <= 30; i++) {
      await tester.pumpWidget(_tag(left: 20.3 + i * 3.37, turn: i * 0.01));
      final calls = callsOf(tester.renderObject(find.byType(Stack)));
      expect((calls.images, calls.pictures), (1, 0), reason: 'frame $i');
      expect(_only, same(image), reason: 'frame $i');
    }
    expect(TornPaper.drawnCount, drawn, reason: 'it was drawn anew');
    final made = ReadyPapers.madeCount;
    await untilReady(tester);
    await tester.pumpAndSettle();
    expect(ReadyPapers.madeCount, made + 1);
    expect(_only, isNot(same(image)));
    expect(image.debugDisposed, isTrue);
  });

  testWidgets('new words on the same paper make nothing; a new size makes '
      'one image, once', (tester) async {
    await tester.pumpWidget(_tag());
    await untilReady(tester);
    final made = ReadyPapers.madeCount;
    await tester.pumpWidget(_tag(words: 'Bartholomew'));
    await tester.pumpAndSettle();
    expect(ReadyPapers.madeCount, made);
    for (var i = 1; i <= 20; i++) {
      await tester.pumpWidget(_tag(width: 120 + i * 2.0));
      expect(ReadyPapers.madeCount, made, reason: 'while its size changes');
    }
    await untilReady(tester);
    await tester.pumpAndSettle();
    expect(ReadyPapers.madeCount, made + 1);
  });

  testWidgets('all together stay under the limit, the oldest go first and '
      'do not come back', (tester) async {
    tester.view
      ..physicalSize = const Size(400, 6000) * 3
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Column(
          children: [
            for (var i = 0; i < 28; i++)
              const DecoratedBox(
                decoration: _paper,
                child: SizedBox(width: 380, height: 200),
              ),
          ],
        ),
      ),
    );
    var most = 0;
    ui.Image? first;
    for (var i = 0; i < 120; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      if (ReadyPapers.images.isNotEmpty) first ??= ReadyPapers.images.first;
      most = math.max(most, ReadyPapers.bytes);
    }
    expect(most, lessThanOrEqualTo(ReadyPapers.most));
    expect(most, greaterThan(ReadyPapers.most ~/ 2));
    expect(ReadyPapers.images.length, lessThan(28));
    expect(first!.debugDisposed, isTrue);
    expect(tester.binding.hasScheduledFrame, isFalse, reason: 'no churn');
  });

  testWidgets('an image is the paper alone: what lies on it changes no '
      'pixel', (tester) async {
    Future<List<int>> imageOver(Widget child) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Align(
            child: DecoratedBox(
              decoration: _paper,
              child: SizedBox(width: 120, height: 44, child: child),
            ),
          ),
        ),
      );
      await untilReady(tester);
      final data = await tester.runAsync(_only.toByteData);
      return data!.buffer.asUint8List();
    }

    final bare = await imageOver(const SizedBox());
    expect(bare.toSet().length, greaterThan(2));
    expect(await imageOver(const Text('Werewolf')), bare);
    expect(await imageOver(const ColoredBox(color: Color(0xFFFF0000))), bare);
  });

  testWidgets('a held role card leaves no image once the finger is up', (
    tester,
  ) async {
    final finger = await tester.createGesture();
    await pumpYourCard(tester);
    await untilReady(tester);
    final before = {for (final p in ReadyPapers.papers) p.shape};
    await finger.down(tester.getCenter(find.byType(FaceDownCard)));
    await tester.pump(const Duration(milliseconds: 900));
    await untilReady(tester);
    final held = {for (final p in ReadyPapers.papers) p.shape};
    expect(find.byType(HeldFace), findsWidgets);
    printOnFailure('held only: ${held.difference(before)}');
    await finger.up();
    await tester.pump(const Duration(seconds: 1));
    await untilReady(tester);
    final after = {for (final p in ReadyPapers.papers) p.shape};
    expect(find.byType(HeldFace), findsNothing);
    expect(after.difference(before), isEmpty);
  });

  testWidgets('no image outlives its piece', (tester) async {
    await pumpTalkTenLong(tester);
    await untilReady(tester);
    final held = ReadyPapers.images;
    expect(held, isNotEmpty);
    await tester.pumpWidget(const SizedBox());
    expect(ReadyPapers.images, isEmpty);
    expect(ReadyPapers.waiting, 0);
    expect(held.every((image) => image.debugDisposed), isTrue);
  });
}

// Counted 24 Dec 2026, a little room on top: 335, 183 and 73 with images,
// 1096, 1519 and 122 with strokes.
const _talkStrokes = 360;
const _talkClips = 200;
const _talkImages = 80;
