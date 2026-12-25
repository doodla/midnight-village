import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import '../test/helpers/end_seated.dart';
import '../test/helpers/end_board_pump.dart';

const _dir = String.fromEnvironment('TEN_DIR');
Future<void> _save(WidgetTester tester, String name) async {
  await tester.runAsync(
    () => Future.wait([
      for (final e in find.byType(Image).evaluate())
        precacheImage((e.widget as Image).image, e),
    ]),
  );
  await tester.pump();
  debugDisableShadows = false;
  final png = await tester.runAsync(() async {
    final image = await captureImage(tester.binding.rootElement!);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    return bytes!.buffer.asUint8List();
  });
  debugDisableShadows = true;
  Directory(_dir).createSync(recursive: true);
  File('$_dir/$name.png').writeAsBytesSync(Uint8List.fromList(png!));
}

void main() {
  for (final size in const [Size(360, 640), Size(360, 780), Size(411, 915)]) {
    for (final (n, r) in [
      ('hang9', () => seatedEnds(10)['one-hanged']!),
      ('hang2', () => seatedEnds(10)['two-hanged']!),
      ('each', () => seatedEnds(10)['one-vote-each']!),
      ('long', () => seatedEnds(10, longNames: true)['one-hanged']!),
      ('nine', () => seatedEnds(9)['one-hanged']!),
    ]) {
      testWidgets('$n $size', (tester) async {
        tester.view.physicalSize = size * 2;
        tester.view.devicePixelRatio = 2;
        addTearDown(tester.view.reset);
        final c = ScrollController();
        await pumpEndBoardOn(tester, r(), controller: c);
        await tester.pump(const Duration(seconds: 1));
        final p = '$n-${size.width.toInt()}x${size.height.toInt()}';
        await _save(tester, p);
        final at = c.hasClients ? c.offset : -1.0;
        final max = c.hasClients ? c.position.maxScrollExtent : -1.0;
        final mid = Offset(size.width / 2, size.height * .45);
        await tester.dragFrom(mid, const Offset(0, 400));
        await tester.pump(const Duration(seconds: 1));
        final down = c.hasClients ? c.offset : -1.0;
        await _save(tester, '$p-top');
        await tester.dragFrom(mid, const Offset(0, -400));
        await tester.pump(const Duration(seconds: 1));
        final up = c.hasClients ? c.offset : -1.0;
        debugPrint('TEN $p opens $at of $max; finger down -> $down; up -> $up');
      });
    }
  }
}
