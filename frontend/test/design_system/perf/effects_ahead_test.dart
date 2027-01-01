import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/perf/effects_ahead.dart';
import 'package:midnight_village/design_system/perf/off_page.dart';

const _moments = [0.2, 0.6, 1.0];

/// Each moment once for each of its pieces.
final _all = _pieces(_moments);

List<double> _pieces(List<double> moments) => [
  for (final moment in moments)
    for (var i = 0; i < EffectsAhead.pieces; i++) moment,
];

/// What was drawn off the page; it times nothing.
class _Drawings {
  final clock = ValueNotifier(-1.0);
  final done = <double>[];
  final images = <ui.Image>[];

  /// What the next drawing does before it ends.
  Future<void> Function()? then;

  Future<void> draw(ui.Image image) async {
    images.add(image);
    final at = clock.value;
    final next = then;
    then = null;
    await next?.call();
    done.add(at);
  }
}

class _Scene extends StatelessWidget {
  const _Scene(this.clock, this.seen);

  final Animation<double> clock;
  final ValueNotifier<double> seen;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: clock,
    builder: (context, _) {
      seen.value = clock.value;
      return const Text('the deal', textDirection: TextDirection.ltr);
    },
  );
}

class _Late extends ImageProvider<_Late> {
  final read = Completer<ImageInfo>();

  @override
  Future<_Late> obtainKey(ImageConfiguration configuration) =>
      SynchronousFuture(this);

  @override
  ImageStreamCompleter loadImage(_Late key, ImageDecoderCallback decode) =>
      OneFrameImageStreamCompleter(read.future);
}

final _scene = find.byType(_Scene, skipOffstage: false);

void main() {
  setUp(EffectsAhead.forget);

  Widget page(
    _Drawings drawings, {
    bool ready = true,
    bool? supported = true,
    Widget child = const SizedBox.expand(),
    Widget? picture,
    Key? key,
  }) => MaterialApp(
    home: EffectsAhead(
      key: key,
      ready: ready,
      supported: supported,
      moments: _moments,
      draw: drawings.draw,
      scene: (context, clock) =>
          Stack(children: [_Scene(clock, drawings.clock), ?picture]),
      child: child,
    ),
  );

  /// The second it stands still, then the drawings.
  Future<void> wait(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  testWidgets('each moment is drawn once, in order, and the scene is then '
      'gone; another visit to the page draws none', (tester) async {
    final drawings = _Drawings();
    await tester.pumpWidget(page(drawings));
    await wait(tester);
    expect(drawings.done, _all);
    expect(_scene, findsNothing);
    expect(drawings.images.every((image) => image.debugDisposed), isTrue);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(page(drawings));
    await wait(tester);
    expect(drawings.done, _all);
  });

  testWidgets('none in a gap of an arrival: the page stands still a whole '
      'second first, and a tap or a frame starts it again', (tester) async {
    const ms = Duration(milliseconds: 1);
    final drawings = _Drawings();
    await tester.pumpWidget(page(drawings));
    await tester.pump();
    for (var i = 0; i < 3; i++) {
      await tester.pump(ms * 300);
      tester.binding.scheduleFrame();
      await tester.pump();
      await tester.pump(ms * 500);
    }
    expect(drawings.images.length, 0, reason: 'a frame in each second');
    final finger = await tester.startGesture(const Offset(200, 200));
    await finger.up();
    await tester.pump(ms * 700);
    expect(drawings.images.length, 0, reason: 'a tap in the last second');
    tester.binding.scheduleFrame();
    await tester.pump(ms * 1000);
    await tester.pump(ms * 500);
    expect(drawings.images.length, 0, reason: 'a frame as the second ends');

    await wait(tester);
    expect(drawings.done, _all);
  });

  testWidgets('the page is not drawn for it: not one frame, to lay the scene '
      'out, move its clock or take it down', (tester) async {
    final drawings = _Drawings();
    await tester.pumpWidget(page(drawings));
    await tester.pump();
    var frames = 0;
    tester.binding.addPersistentFrameCallback((_) => frames++);
    final asked = <bool>[];
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      asked.add(tester.binding.hasScheduledFrame);
    }
    expect(drawings.done, _all);
    expect(asked, everyElement(isFalse));
    expect(frames, 0);
  });

  testWidgets('a picture of the scene that is still being read is waited for, '
      'and asks the page for no frame as it comes', (tester) async {
    final drawings = _Drawings();
    final picture = _Late();
    final image = (await tester.runAsync(createTestImage))!;
    await tester.pumpWidget(page(drawings, picture: Image(image: picture)));
    await wait(tester);
    expect(drawings.images, isEmpty);
    expect(_scene, findsNothing);

    picture.read.complete(ImageInfo(image: image));
    await tester.idle();
    expect(tester.binding.hasScheduledFrame, isFalse);
    await wait(tester);
    await wait(tester);
    expect(drawings.done, _all);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });

  testWidgets('a touch or an arrival stops it after the piece it is at, until '
      'the page has been still for a second again', (tester) async {
    final seat = ValueNotifier(0);
    addTearDown(seat.dispose);
    final table = ListenableBuilder(
      listenable: seat,
      builder: (context, _) => Text('seats ${seat.value}'),
    );
    final arrives = [
      () async => seat.value++,
      () async => (await tester.startGesture(const Offset(200, 200))).up(),
    ];
    for (final (i, arrive) in arrives.indexed) {
      EffectsAhead.forget();
      final drawings = _Drawings()..then = arrive;
      await tester.pumpWidget(page(drawings, child: table, key: ValueKey(i)));
      await wait(tester);
      expect(drawings.images, hasLength(1));
      expect(tester.hasRunningAnimations, isFalse);
      await tester.pump(const Duration(milliseconds: 300));
      expect(drawings.images, hasLength(1));
      await wait(tester);
      expect(drawings.done, _all);

      seat.value++;
      await wait(tester);
      expect(drawings.done, _all, reason: 'once, whoever sits down after');
    }
  });

  testWidgets('a page drawn on its own thread has its child alone', (
    tester,
  ) async {
    final drawings = _Drawings();
    await tester.pumpWidget(page(drawings, supported: null));
    await wait(tester);
    expect(drawings.images, isEmpty);
    expect(
      find.descendant(
        of: find.byType(EffectsAhead),
        matching: find.byType(OffPage),
      ),
      findsNothing,
    );
  });

  testWidgets('none under a finger that rests, and no frame asked for; they '
      'come once it lifts', (tester) async {
    final drawings = _Drawings();
    await tester.pumpWidget(page(drawings, ready: false));
    final finger = await tester.startGesture(const Offset(200, 200));
    final second = await tester.startGesture(const Offset(300, 200));
    await tester.pumpWidget(page(drawings));
    await wait(tester);
    await finger.up();
    await wait(tester);
    expect(drawings.images, isEmpty);
    expect(tester.binding.hasScheduledFrame, isFalse);

    await second.up();
    await wait(tester);
    expect(drawings.done, _all);
  });

  testWidgets('a finger put down between two moments holds back the next', (
    tester,
  ) async {
    final drawings = _Drawings();
    late TestGesture finger;
    drawings.then = () async {
      finger = await tester.startGesture(const Offset(200, 200));
    };
    await tester.pumpWidget(page(drawings));
    await wait(tester);
    expect(drawings.done, [0.2]);
    await finger.up();
    await wait(tester);
    expect(drawings.done, _all);
  });

  testWidgets('none while a list still scrolls after the finger', (
    tester,
  ) async {
    final drawings = _Drawings();
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    final list = ListView(
      controller: scroll,
      children: [for (var i = 0; i < 200; i++) Text('row $i')],
    );
    await tester.pumpWidget(page(drawings, ready: false, child: list));
    await tester.fling(find.byType(ListView), const Offset(0, -300), 3000);
    await tester.pumpWidget(page(drawings, child: list));
    var moved = 0;
    while (scroll.position.isScrollingNotifier.value) {
      expect(drawings.images, isEmpty);
      await tester.pump(const Duration(milliseconds: 50));
      moved++;
    }
    expect(moved, greaterThan(5));
    await wait(tester);
    expect(drawings.done, _all);
  });

  testWidgets('not ready, it stops; ready again, the rest are drawn', (
    tester,
  ) async {
    final drawings = _Drawings();
    final first = Completer<void>();
    drawings.then = () => first.future;
    await tester.pumpWidget(page(drawings));
    await wait(tester);
    expect(drawings.images, hasLength(1));
    await tester.pumpWidget(page(drawings, ready: false));
    first.complete();
    await wait(tester);
    expect(_scene, findsNothing);
    expect(drawings.done, [0.2]);

    final next = Completer<void>();
    drawings.then = () => next.future;
    await tester.pumpWidget(page(drawings));
    await wait(tester);
    tester.binding.scheduleFrame();
    await tester.pump();
    next.complete();
    await tester.pump();
    await tester.pump();
    expect(_scene, findsOneWidget, reason: 'it waits for a still second');
    await tester.pumpWidget(page(drawings, ready: false));
    await tester.pump();
    expect(_scene, findsNothing, reason: 'and not once it is not wanted');

    await tester.pumpWidget(page(drawings));
    await wait(tester);
    expect(drawings.done, _all);
  });

  testWidgets('the pieces of a moment are the whole page, in reading order', (
    tester,
  ) async {
    final colors = [
      for (var i = 0; i < EffectsAhead.pieces; i++) Color(0xFF000000 + i * 3),
    ];
    final images = <ui.Image>[];
    await tester.pumpWidget(
      MaterialApp(
        home: EffectsAhead(
          ready: true,
          supported: true,
          moments: const [1],
          draw: (image) async => images.add(image.clone()),
          scene: (context, clock) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var row = 0; row < EffectsAhead.down; row++)
                Expanded(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (var at = 0; at < EffectsAhead.across; at++)
                        Expanded(
                          child: ColoredBox(
                            color: colors[row * EffectsAhead.across + at],
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
          child: const SizedBox.expand(),
        ),
      ),
    );
    await wait(tester);
    await tester.runAsync(() async {
      final seen = [
        for (final image in images)
          (await image.toByteData())!.getUint32(
            (image.height ~/ 2 * image.width + image.width ~/ 2) * 4,
          ),
      ];
      expect(seen, [
        for (var i = 0; i < EffectsAhead.pieces; i++) i * 3 * 256 + 255,
      ]);
    });
    for (final image in images) {
      image.dispose();
    }
  });

  testWidgets('ready again while the last drawing still runs, it goes on', (
    tester,
  ) async {
    final drawings = _Drawings();
    final first = Completer<void>();
    drawings.then = () => first.future;
    await tester.pumpWidget(page(drawings));
    await wait(tester);
    await tester.pumpWidget(page(drawings, ready: false));
    await tester.pumpWidget(page(drawings));
    first.complete();
    await wait(tester);
    expect(drawings.done, _all);
  });

  testWidgets('a drawing that fails is not counted, its picture is let go, '
      'and it is drawn when next ready', (tester) async {
    final drawings = _Drawings();
    drawings.then = () async => throw StateError('no picture');
    await tester.pumpWidget(page(drawings));
    await wait(tester);
    expect(tester.takeException(), isStateError);
    expect(drawings.done, isEmpty);
    expect(drawings.images.single.debugDisposed, isTrue);
    expect(_scene, findsNothing);

    await tester.pumpWidget(page(drawings, ready: false));
    await tester.pumpWidget(page(drawings));
    await wait(tester);
    expect(drawings.done, _all);
  });

  testWidgets('after the page was away they are all drawn again, one that '
      'was under way too', (tester) async {
    void life(List<AppLifecycleState> states) =>
        states.forEach(tester.binding.handleAppLifecycleStateChanged);
    const away = [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ];
    const back = [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ];
    final drawings = _Drawings();
    await tester.pumpWidget(page(drawings));
    await wait(tester);
    life(away);
    life(back);
    await wait(tester);
    expect(drawings.done, [..._all, ..._all]);

    EffectsAhead.forget();
    drawings.done.clear();
    final first = Completer<void>();
    drawings.then = () => first.future;
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(page(drawings));
    await wait(tester);
    life(away);
    life(back);
    first.complete();
    await wait(tester);
    expect(drawings.done, [0.2, ..._all]);
  });

  testWidgets('left while a drawing runs, nothing more is drawn or thrown', (
    tester,
  ) async {
    final drawings = _Drawings();
    final first = Completer<void>();
    drawings.then = () => first.future;
    await tester.pumpWidget(page(drawings));
    await wait(tester);
    await tester.pumpWidget(const SizedBox());
    first.complete();
    await wait(tester);
    expect(drawings.images, hasLength(1));
    expect(drawings.images.single.debugDisposed, isTrue);
  });

  testWidgets('left within the second, nothing is left waiting', (
    tester,
  ) async {
    await tester.pumpWidget(page(_Drawings()));
    await tester.pump();
  });
}
