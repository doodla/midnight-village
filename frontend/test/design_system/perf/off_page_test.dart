import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/perf/off_page.dart';

void main() {
  testWidgets('nothing off the page is painted, read out, touched, focused or '
      'moved by the page', (tester) async {
    final semantics = tester.ensureSemantics();
    final painted = <Canvas>[];
    var taps = 0, ticks = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: OffPage(
          child: CustomPaint(
            painter: _Seen(painted),
            child: Column(
              children: [
                TextButton(
                  autofocus: true,
                  onPressed: () => taps++,
                  child: const Text('secret of nobody'),
                ),
                _Ticks(() => ticks++),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 1));
    expect(painted, isEmpty);
    expect(find.bySemanticsLabel('secret of nobody'), findsNothing);
    await tester.tapAt(tester.getCenter(find.text('secret of nobody')));
    expect(taps, 0);
    expect(
      Focus.of(tester.element(find.text('secret of nobody'))).hasFocus,
      isFalse,
    );
    expect(ticks, 0);
    semantics.dispose();
  });

  testWidgets('drawn when asked, as large as it is on the glass, and its one '
      'dot is read', (tester) async {
    final painted = <Canvas>[];
    await tester.pumpWidget(
      Center(
        child: SizedBox(
          width: 40,
          height: 30,
          child: OffPage(child: CustomPaint(painter: _Seen(painted))),
        ),
      ),
    );
    final page = tester.renderObject<RenderOffPage>(
      find.byWidgetPredicate((w) => w.runtimeType.toString() == '_OffPage'),
    );
    final image = page.draw(2);
    expect(painted, hasLength(1));
    expect((image.width, image.height), (80, 60));
    await tester.runAsync(() async {
      final bytes = (await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      ))!;
      expect(bytes.getUint32(0), 0xFF0000FF);
      await drawNow(image);
    });
    image.dispose();
  });
}

class _Seen extends CustomPainter {
  _Seen(this.painted);

  final List<Canvas> painted;

  @override
  void paint(Canvas canvas, Size size) {
    painted.add(canvas);
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xFFFF0000),
    );
  }

  @override
  bool shouldRepaint(_Seen old) => false;
}

class _Ticks extends StatefulWidget {
  const _Ticks(this.tick);

  final VoidCallback tick;

  @override
  State<_Ticks> createState() => _TicksState();
}

class _TicksState extends State<_Ticks> with SingleTickerProviderStateMixin {
  late final _ticker = createTicker((_) => widget.tick());

  @override
  void initState() {
    super.initState();
    _ticker.start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox();
}
