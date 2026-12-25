// wip, by hand: draws "Play with 5", then the lifted cards leaving, frame by
// frame, to build/film/NN.png. `flutter test test_screens/film_cards_test.dart`.
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import '../test/helpers/mock_http_client.dart';
import '../test/helpers/table_setup.dart';

void main() {
  testWidgets('film', (tester) async {
    tester.view.physicalSize = const Size(411, 869);
    tester.view.devicePixelRatio = 1;
    debugDisableShadows = false;
    final lobby = v2Lobby('offer_automatic');
    lobby['settings'] = {
      ...lobby['settings'] as Map<String, dynamic>,
      'dealt': lobby['deck_cards'],
    };
    final setup = await TableSetup.pump(tester, lobby: lobby, viewer: 'Ana');
    final path = '/lobbies/${setup.code}/use-offer/';
    final held = setup.http.hold(method: 'POST', path: path);
    setup.http.answer('POST', path, v2Lobby('use_offer_automatic'));
    Future<void> load() => tester.runAsync(
      () => Future.wait([
        for (final e in find.byType(Image).evaluate())
          precacheImage((e.widget as Image).image, e),
      ]),
    );
    await load();
    await setup.settle(tester);
    var n = 0;
    Future<void> shot() async {
      final png = await tester.runAsync(() async {
        final image = await captureImage(tester.binding.rootElement!);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        return bytes!.buffer.asUint8List();
      });
      File('build/film/${(n++).toString().padLeft(2, '0')}.png')
        ..parent.createSync(recursive: true)
        ..writeAsBytesSync(png!);
    }

    await shot();
    await tester.tap(find.text(TableCopy.playWith.fill({'n': 5})));
    await tester.pump();
    await load();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));
    await shot();
    await tester.tap(find.textContaining('Take out'));
    await tester.pump();
    await load();
    await tester.pump();
    for (var i = 0; i < 10; i++) {
      await shot();
      await tester.pump(const Duration(milliseconds: 60));
    }
    await setup.settle(tester);
    await shot();
    debugDisableShadows = true;
    held.release();
    await setup.settle(tester);
    await setup.close(tester);
  });
}
