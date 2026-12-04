import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/primitives/cut_title.dart';
import 'package:midnight_village/design_system/skin/dress.dart';
import 'package:midnight_village/design_system/skin/paper_parts.dart';
import 'package:midnight_village/design_system/skin/skin_id.dart';

import '../../helpers/cut_title_rules.dart';
import '../../helpers/pump_skinned.dart';
import '../../helpers/table_setup.dart';

// The game's name cut from paper (`CutTitle`): the same picture every time it
// is built, a heading heard once, and a title that keeps its size whatever the
// phone's text size and gives way, smaller, to what stands under it. Every
// screen state that draws it is swept too (cut_title_rules.dart).

const _form = SizedBox(height: 300, width: double.infinity);

Widget _title({
  double? room,
  double width = 364,
  bool keyboard = false,
  Widget below = _form,
  double? hold,
}) {
  final title = SizedBox(
    width: width,
    child: CutTitle(
      JoinCopy.title,
      gap: Space.lgPlus,
      hold: hold,
      below: below,
    ),
  );
  return DressScope(
    dress: Dress.paper,
    child: room == null
        ? title
        : BodyRoom(height: room, keyboard: keyboard, child: title),
  );
}

/// The letters' own render box.
final _cut = find.byElementPredicate(
  (e) =>
      e is LeafRenderObjectElement &&
      CutTitle.letterSizeOf(e.renderObject) != null,
);

double _size(WidgetTester tester) =>
    CutTitle.letterSizeOf(_cut.evaluate().single.renderObject)!;

/// The letters' size in the skin the tests pump.
final _full =
    SkinId.fallback.skin.dressedUp!.typography.heroTitle.fontSize! *
    SkinId.fallback.skin.dressedUp!.parts.title.scale;

Future<Uint8List> _picture(WidgetTester tester) async {
  final bytes = await tester.runAsync(() async {
    final image = await captureImage(_cut.evaluate().single);
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    image.dispose();
    return data!.buffer.asUint8List();
  });
  return bytes!;
}

void main() {
  test('the hand that sets the letters down is fixed: the same every time, '
      'within its turn and nudge, and not still', () {
    const parts = TitleParts.standard;
    final once = parts.jitter(15);
    expect(parts.jitter(15), once);
    for (final (turn, nudge) in once) {
      expect(turn.abs(), lessThanOrEqualTo(parts.turn));
      expect(nudge.abs(), lessThanOrEqualTo(parts.nudge));
    }
    expect(once.map((j) => j.$1).toSet().length, 15);
  });

  testWidgets('the title is the same picture every time it is built', (
    tester,
  ) async {
    await pumpSkinned(tester, _title());
    final first = await _picture(tester);
    await pumpSkinned(tester, const SizedBox());
    await pumpSkinned(tester, _title());
    expect(await _picture(tester), first);
  });

  testWidgets('the title is the picture pinned for every build', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(412, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await pumpSkinned(tester, _title());
    await expectLater(_cut, matchesGoldenFile('goldens/cut_title.png'));
  }, tags: ['golden']);

  testWidgets('a screen reader hears the name once, as a heading', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await pumpSkinned(tester, _title());
    final heard = find.bySemanticsLabel(JoinCopy.title);
    expect(heard, findsOneWidget);
    expect(tester.getSemantics(heard).flagsCollection.isHeader, isTrue);
    semantics.dispose();
  });

  testWidgets('larger text leaves the title at its size', (tester) async {
    await pumpSkinned(tester, _title(room: 800));
    final asSet = _size(tester);
    expect(asSet, _full);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pump();
    expect(_size(tester), asSet);
    // The rule every screen state is swept with says so too.
    final screen = tester.view.physicalSize / tester.view.devicePixelRatio;
    expect(cutTitleProblems(tester, screen), isEmpty);
  });

  testWidgets('with too little room the title gives way, smaller, and the '
      'form keeps its place under it', (tester) async {
    await pumpSkinned(tester, _title(room: 400));
    expect(_size(tester), lessThan(_full));
    expect(
      _size(tester),
      greaterThanOrEqualTo(_full * TitleParts.standard.least),
    );
    final title = tester.getRect(_cut);
    final form = tester.getRect(find.byWidget(_form));
    expect(title.bottom, lessThanOrEqualTo(form.top));
    expect(form.bottom - title.top, lessThanOrEqualTo(400));
  });

  testWidgets('a form taller than its hold grows down under the title: the '
      'title keeps the size and place its hold gives it', (tester) async {
    const taller = SizedBox(height: 360, width: double.infinity);
    // Where the letters stand in the title's own box (the test centres it).
    Rect inBox() {
      final top = tester.getTopLeft(find.byType(CutTitle));
      return tester.getRect(_cut).shift(-top);
    }

    await pumpSkinned(tester, _title(room: 420));
    final held = inBox();
    await pumpSkinned(tester, _title(room: 420, below: taller, hold: 300));
    expect(inBox(), held);
    expect(
      tester.renderObject<RenderBox>(find.byType(CutTitle)),
      isA<HeldBox>(),
    );
    expect((tester.renderObject(find.byType(CutTitle)) as HeldBox).growth, 60);
  });

  testWidgets('on a narrow column the title is set smaller, never cut', (
    tester,
  ) async {
    await pumpSkinned(tester, _title(width: 200));
    expect(_size(tester), lessThan(_full));
    expect(tester.getSize(_cut).width, lessThan(200));
  });

  testWidgets('with the keyboard up and no room for its full size the title '
      'steps aside, whole, and is back when the keyboard goes', (tester) async {
    await pumpSkinned(tester, _title(room: 400, keyboard: true));
    expect(_cut, findsNothing);
    expect(
      tester.getRect(find.byWidget(_form)).top,
      tester.getRect(find.byType(CutTitle)).top,
    );
    await pumpSkinned(tester, _title(room: 400));
    expect(_size(tester), lessThan(_full));
    await pumpSkinned(tester, _title(room: 800, keyboard: true));
    expect(_size(tester), _full);
  });

  testWidgets('01 in landscape with the keyboard up: no shrunken title at the '
      'top, the name field above the keyboard', (tester) async {
    const screen = Size(784, 411.43);
    const keyboard = 180.0;
    tester.view.physicalSize = screen;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await TableSetup.pump(tester, keyboard: keyboard);
    expect(_cut, findsNothing);
    expect(cutTitleProblems(tester, screen), isEmpty);
    final field = tester.getRect(find.byType(TextField).first);
    expect(field.bottom, lessThanOrEqualTo(screen.height - keyboard));
  });
}
