// What the stand-in board's two test files share: the phone, the pictures,
// the counting canvas.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/standin/standin_art.dart';
import 'package:midnight_village/features/game/presentation/shell/standin/standin_board.dart';

/// A folder for pictures; none are saved without it.
const standinOut = String.fromEnvironment('STANDIN_OUT');

void standinPhone(WidgetTester tester, Size size, double ratio) {
  tester.view
    ..physicalSize = size * ratio
    ..devicePixelRatio = ratio;
  addTearDown(tester.view.reset);
}

Future<void> loadStandin(WidgetTester tester) async {
  final uses = [
    for (final element in find.byType(StandinBoard).evaluate())
      for (final provider
          in ((element as StatefulElement).state as StandinBoardState)
              .pictures
              .providers)
        (provider, element as Element),
    for (final element in find.byType(Image).evaluate())
      ((element.widget as Image).image, element),
  ];
  await tester.runAsync(
    () => Future.wait([
      for (final (provider, context) in uses) precacheImage(provider, context),
    ]),
  );
  await tester.pump();
}

Future<ui.Image> standinShot(WidgetTester tester) async =>
    (await tester.runAsync(() => captureImage(tester.binding.rootElement!)))!;

Future<void> saveStandin(WidgetTester tester, String name) async {
  if (standinOut.isEmpty) return;
  final image = await standinShot(tester);
  final bytes = await tester.runAsync(
    () => image.toByteData(format: ui.ImageByteFormat.png),
  );
  image.dispose();
  File('$standinOut/$name.png')
    ..parent.createSync(recursive: true)
    ..writeAsBytesSync(bytes!.buffer.asUint8List());
}

/// The recorder with the one push it lacks (today's talk filters a colour).
class StandinRecorder extends TestRecordingPaintingContext {
  StandinRecorder() : super(TestRecordingCanvas());

  @override
  ColorFilterLayer pushColorFilter(
    Offset offset,
    ColorFilter colorFilter,
    PaintingContextCallback painter, {
    ColorFilterLayer? oldLayer,
  }) {
    painter(this, offset);
    return oldLayer ?? ColorFilterLayer(colorFilter: colorFilter);
  }
}

/// What one whole paint of the screen asks of the canvas.
Map<String, int> standinDrawn(WidgetTester tester) {
  final context = StandinRecorder();
  // ignore: invalid_use_of_protected_member
  tester.binding.renderViews.first.child!.paint(context, Offset.zero);
  final counts = <String, int>{};
  for (final call in (context.canvas as TestRecordingCanvas).invocations) {
    final name = '${call.invocation.memberName}'.split('"')[1];
    if (name.startsWith('draw') ||
        name.startsWith('clip') ||
        name == 'saveLayer') {
      counts[name] = (counts[name] ?? 0) + 1;
    }
  }
  return counts;
}

void standinSay(String what, Object value) =>
    // ignore: avoid_print
    print('standin(${boardStandin ? 'on' : 'off'}) $what: $value');
