import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/skin/skin_id.dart';
import 'package:midnight_village/design_system/skin/skin_theme.dart';
import 'package:midnight_village/features/settings/presentation/settings_layer.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show MaterialApp;

import '../../helpers/finger.dart';
import 'package:midnight_village/features/settings/presentation/settings_opener.dart';

// What a screen draws over itself moves without the screen being painted
// again, and so does the settings' sheet.

class _Counted extends CustomPainter {
  _Counted(this.painted);

  final VoidCallback painted;

  @override
  void paint(Canvas canvas, Size size) => painted();

  @override
  bool shouldRepaint(_Counted old) => false;
}

void main() {
  testWidgets('a card moving over the screen, and the sheet coming up, paint '
      'the screen no second time', (tester) async {
    var paints = 0;
    final at = ValueNotifier(0.0);
    addTearDown(at.dispose);
    final portal = OverlayPortalController();
    await tester.pumpWidget(
      MaterialApp(
        theme: skinTheme(SkinId.fallback.skin),
        home: ProviderScope(
          child: SettingsLayer(
            atTable: true,
            child: OverlayPortal(
              controller: portal,
              overlayChildBuilder: (_) => ValueListenableBuilder(
                valueListenable: at,
                builder: (_, top, _) => Positioned(
                  top: top,
                  left: 0,
                  child: const ColoredBox(
                    color: Color(0xFF000000),
                    child: SizedBox.square(dimension: 40),
                  ),
                ),
              ),
              child: CustomPaint(
                painter: _Counted(() => paints++),
                child: const SizedBox.expand(),
              ),
            ),
          ),
        ),
      ),
    );
    portal.show();
    await tester.pumpAndSettle();
    paints = 0;
    for (var i = 0; i < 10; i++) {
      at.value += 10;
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(paints, 0);

    await pressLikeAFinger(tester, find.byType(SettingsOpener));
    await tester.pumpAndSettle();
    expect(paints, 0);
  });

  testWidgets('the dimming and the sheet come and go with no layer of '
      'opacity', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: skinTheme(SkinId.fallback.skin),
        home: const ProviderScope(
          child: SettingsLayer(atTable: true, child: SizedBox.expand()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // At 255 the engine draws straight on, with no surface of its own.
    Iterable<Layer> faded() =>
        tester.layers.whereType<OpacityLayer>().where((l) => l.alpha != 255);
    expect(faded(), isEmpty);

    Future<List<double>> follow() async {
      final darks = <double>[];
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 20));
        expect(faded(), isEmpty, reason: 'frame $i');
        if (find.byType(BoardDim).evaluate().isEmpty) break;
        darks.add(tester.widget<BoardDim>(find.byType(BoardDim)).ink.value);
      }
      return darks;
    }

    await pressLikeAFinger(tester, find.byType(SettingsOpener));
    final opening = await follow();
    expect(opening, [...opening]..sort());
    expect(opening.toSet().length, greaterThan(5));
    await tester.pumpAndSettle();
    await pressLikeAFinger(tester, find.byType(SettingsOpener));
    final closing = await follow();
    expect(closing.reversed, [...closing]..sort());
    expect(closing.toSet().length, greaterThan(5));
  });
}
