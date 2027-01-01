import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/perf/off_page.dart';

const _size = Size(40, 30);

void main() {
  /// The place beside a page that says [word] to what is under it.
  Future<OffPageElement> place(WidgetTester tester, {String word = ''}) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => _Word(
            word,
            child: ViewAnchor(
              view: OffPage(view: View.of(context)),
              child: const SizedBox.expand(),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    return tester.element<OffPageElement>(
      find.byType(OffPage, skipOffstage: false),
    );
  }

  testWidgets('nothing off the page is painted, read out, touched, focused or '
      'moved by the page, and it asks the page for no frame', (tester) async {
    final semantics = tester.ensureSemantics();
    final painted = <Canvas>[];
    var taps = 0, ticks = 0;
    final off = await place(tester);
    Widget scene(int at) => LayoutBuilder(
      builder: (context, _) => CustomPaint(
        painter: _Seen(painted),
        child: Material(
          child: Column(
            children: [
              TextButton(
                autofocus: true,
                onPressed: () => taps++,
                child: Text('secret of nobody $at'),
              ),
              _Ticks(() => ticks++),
            ],
          ),
        ),
      ),
    );
    void show(int at) =>
        off.show(scene(at), size: const Size(400, 300), pixelRatio: 1);
    Finder words(int at) => find.text('secret of nobody $at');

    show(1);
    expect(words(1), findsOneWidget);
    show(2);
    expect(words(2), findsOneWidget);
    expect(tester.binding.hasScheduledFrame, isFalse);
    painted.clear();
    await tester.pump(const Duration(seconds: 1));
    expect(painted, isEmpty);
    expect(find.bySemanticsLabel('secret of nobody 2'), findsNothing);
    await tester.tapAt(tester.getCenter(words(2)));
    expect(taps, 0);
    expect(Focus.of(tester.element(words(2))).hasFocus, isFalse);
    expect(ticks, 0);

    await tester.pump();
    off.clear();
    expect(words(2), findsNothing);
    expect(tester.binding.hasScheduledFrame, isFalse);
    semantics.dispose();
  });

  testWidgets('it has what the page has over it, as it is when it is drawn', (
    tester,
  ) async {
    final off = await place(tester, word: 'one');
    final heard = <String>[];
    final scene = Builder(
      builder: (context) {
        heard.add(_Word.of(context));
        return const SizedBox();
      },
    );
    off.show(scene, size: _size, pixelRatio: 1);
    expect(await place(tester, word: 'two'), same(off));
    expect(heard, ['one']);
    off.show(scene, size: _size, pixelRatio: 1);
    expect(heard, ['one', 'two']);
  });

  testWidgets('each is built anew: nothing is on its way from the last one', (
    tester,
  ) async {
    final off = await place(tester);
    for (final at in [1.0, 0.0]) {
      off.show(
        Directionality(
          textDirection: TextDirection.ltr,
          child: AnimatedOpacity(
            opacity: at,
            duration: const Duration(seconds: 1),
            child: const Text('there'),
          ),
        ),
        size: _size,
        pixelRatio: 1,
      );
      final fade = tester.widget<FadeTransition>(
        find.descendant(
          of: find.byType(AnimatedOpacity, skipOffstage: false),
          matching: find.byType(FadeTransition, skipOffstage: false),
        ),
      );
      expect(fade.opacity.value, at);
    }
  });

  testWidgets('a part is drawn when asked, as large as it is on the glass, '
      'and its one dot is read', (tester) async {
    final off = await place(tester);
    off.show(CustomPaint(painter: _Seen([])), size: _size, pixelRatio: 2);
    final image = off.draw(const Rect.fromLTWH(0, 15, 40, 15));
    expect((image.width, image.height), (80, 30));
    await tester.runAsync(() async {
      final bytes = (await image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      ))!;
      expect(bytes.getUint32(0), 0x0000FFFF, reason: 'its lower half is blue');
      await drawNow(image);
    });
    image.dispose();
  });
}

class _Word extends InheritedWidget {
  const _Word(this.word, {required super.child});

  final String word;

  static String of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_Word>()!.word;

  @override
  bool updateShouldNotify(_Word old) => word != old.word;
}

class _Seen extends CustomPainter {
  _Seen(this.painted);

  final List<Canvas> painted;

  @override
  void paint(Canvas canvas, Size size) {
    painted.add(canvas);
    final half = Offset(0, size.height / 2);
    canvas
      ..drawRect(Offset.zero & size, Paint()..color = const Color(0xFFFF0000))
      ..drawRect(half & size, Paint()..color = const Color(0xFF0000FF));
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
