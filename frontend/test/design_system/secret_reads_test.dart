import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/healing/healing.dart';
import 'package:midnight_village/design_system/board/board_pictures.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/load_once_bundle.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/design_system/primitives/art_picture.dart';
import 'package:midnight_village/design_system/primitives/asked_again.dart';
import 'package:midnight_village/design_system/skin/skin_id.dart';
import 'package:midnight_village/design_system/skin_loader.dart';

import '../helpers/real_wait.dart';

class _Line extends CachingAssetBundle {
  _Line(this.read);
  final Future<ByteData> Function(String key) read;
  final asked = <String>[];

  @override
  Future<ByteData> load(String key) {
    asked.add(key);
    return read(key);
  }
}

/// Fail one actual resize at the decoder boundary. The web bundle still
/// holds the same good source and another width can use it immediately.
class _Resize extends LoadOnceBundle {
  _Resize(super.inner);
  bool failNext = false;

  @override
  Future<ui.ImmutableBuffer> loadBuffer(String key) async {
    final buffer = await super.loadBuffer(key);
    if (!failNext) return buffer;
    failNext = false;
    buffer.dispose();
    return ui.ImmutableBuffer.fromUint8List(Uint8List(8));
  }
}

Future<bool> _decode(ImageProvider provider, AssetBundle bundle) {
  final result = Completer<bool>();
  final stream = provider.resolve(ImageConfiguration(bundle: bundle));
  final listener = ImageStreamListener((info, _) {
    info.dispose();
    result.complete(true);
  }, onError: (_, _) => result.complete(false));
  stream.addListener(listener);
  return result.future.whenComplete(() => stream.removeListener(listener));
}

void main() {
  const clock = HealTiming();
  final skin = SkinId.fallback.skin;
  final door = skin.art.streetDoor.path;
  final portrait = skin.art.role(RoleId.seer);

  for (final returnBy in ['tab', 'network']) {
    testWidgets(
      'returning by $returnBy immediately restores a lost portrait in the widget '
      'and the painted board',
      (tester) async {
        final bytes = (await tester.runAsync(
          () => rootBundle.load(portrait.path),
        ))!;
        final state = tester.binding.handleAppLifecycleStateChanged;
        state(ui.AppLifecycleState.resumed);
        final strict = AskedAgain.debugOnError;
        final lost = <(String, String)>[];
        AskedAgain.debugOnError = (path, error) =>
            lost.add((path, error.toString()));
        addTearDown(() => AskedAgain.debugOnError = strict);
        var online = false;
        final line = _Line(
          (_) => online
              ? Future.value(bytes)
              : Future.error(StateError('offline')),
        );
        final returns = StreamController<void>.broadcast();
        addTearDown(returns.close);
        final bundle = LoadOnceBundle(line, online: () => returns.stream);
        var warmed = false;
        final release = bundle.warmTogether([portrait.path], (path) async {
          await bundle.load(path);
          return warmed = true;
        });
        final reader = PictureReader();
        addTearDown(reader.close);
        addTearDown(release);
        final first = await reader.read(portrait, bundle);
        ui.Image? board;
        first.whenLate((image) => board = image);
        addTearDown(() => board?.dispose());
        await tester.pumpWidget(
          DefaultAssetBundle(
            bundle: bundle,
            child: MediaQuery(
              data: const MediaQueryData(),
              child: Directionality(
                textDirection: TextDirection.ltr,
                child: Center(
                  child: SizedBox.square(
                    dimension: 80,
                    child: ArtPicture(portrait),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(lost.length, greaterThanOrEqualTo(2));
        for (final (path, error) in lost) {
          expect(path, portrait.path);
          expect(error, contains('offline'));
        }
        for (var i = 0; i < 4; i++) {
          await tester.pump(clock.retryAfter(i));
          await tester.pump();
        }
        expect(line.asked, hasLength(5));
        online = true;
        if (returnBy == 'network') {
          returns.add(null);
        } else {
          state(ui.AppLifecycleState.inactive);
          state(ui.AppLifecycleState.hidden);
          returns.add(null);
          await tester.pump();
          expect(line.asked, hasLength(5));
          state(ui.AppLifecycleState.inactive);
          state(ui.AppLifecycleState.resumed);
        }
        await tester.pump();
        returns.add(null);
        await tester.pump();
        expect(warmed, isTrue);
        expect(line.asked, hasLength(6));
        // No elapsed fake time. The shared recovery starts both real decodes.
        expect(board != null || PictureReader.underway.isNotEmpty, isTrue);
        await untilReal(
          tester,
          () =>
              board != null &&
              tester
                  .widgetList<RawImage>(find.byType(RawImage))
                  .any((w) => w.image != null),
          what: 'the recovered portrait',
        );
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(clock.maxRetry);
        expect(line.asked, hasLength(6));
      },
    );
  }

  testWidgets(
    'a pending picture spanning reconnect gets one more try at the new density',
    (tester) async {
      final returns = StreamController<void>.broadcast();
      addTearDown(returns.close);
      final old = Completer<ByteData>();
      final line = _Line((_) => old.future);
      final bundle = LoadOnceBundle(line, online: () => returns.stream);
      final sizes = <int>[];
      Future<bool> decode(String path, int ratio) async {
        sizes.add(ratio);
        await bundle.load(path);
        return true;
      }

      final leave = bundle.warmTogether(['a'], (path) => decode(path, 1));
      final release = bundle.warmTogether(['a'], (path) => decode(path, 3));
      leave();
      returns
        ..add(null)
        ..add(null);
      await tester.pump();
      expect(sizes, [1]);
      old.completeError(StateError('old failure'));
      await tester.pump();
      expect(sizes, [1, 3]);
      await tester.pump(clock.firstRetry);
      expect(sizes, [1, 3, 3]);
      release();
      expect(returns.hasListener, isFalse);
      returns.add(null);
      await tester.pump(clock.maxRetry);
      expect(line.asked, hasLength(3));
    },
  );

  testWidgets('old cached thumbnail does not vouch for new corrupt bytes', (
    tester,
  ) async {
    final bytes = (await tester.runAsync(
      () => rootBundle.load(portrait.path),
    ))!;
    var damaged = false;
    final line = _Line((_) async => damaged ? ByteData(8) : bytes);
    final bundle = LoadOnceBundle(line);
    final thumbnail = portrait.decodedFor(const Size.square(10), 1);
    final checks = <bool>[];
    VoidCallback enter() => bundle.warmTogether([portrait.path], (_) async {
      final ok = await _decode(thumbnail, bundle);
      checks.add(ok);
      return ok;
    });
    final leave = enter();
    await untilReal(tester, () => checks.isNotEmpty, what: 'first decode');
    expect(checks, [true]);
    leave();
    bundle.clear();
    damaged = true;
    await bundle.load(portrait.path);
    addTearDown(enter());
    await untilReal(
      tester,
      () => checks.length == 2,
      what: 'replacement decode',
    );
    expect(checks, [true, false]);
    damaged = false;
    await tester.pump(clock.firstRetry);
    await untilReal(tester, () => checks.length == 3, what: 'recovered decode');
    expect(checks, [true, false, true]);
    expect(line.asked, hasLength(3));
  });

  for (final reports in [true, false]) {
    testWidgets(
      'secrets wait for the first picture within a bound (reported: $reports)',
      (tester) async {
        final opening = Completer<void>();
        final line = _Line(
          (key) => key == door
              ? Future.value(ByteData(1))
              : Future.error(StateError('offline')),
        );
        var done = false;
        final loading = SkinLoader(
          bundle: LoadOnceBundle(line),
          devicePixelRatio: () => 1,
        ).prepare(skin, opening: opening.future).then((_) => done = true);
        await tester.pump();
        expect(line.asked, [door]);
        final tick = const Duration(milliseconds: 1);
        if (reports) {
          opening.complete();
        } else {
          await tester.pump(clock.lostAfter - tick);
        }
        expect(line.asked, [door]);
        expect(done, isFalse);
        await tester.pump(tick);
        expect(line.asked, contains(portrait.path));
        expect(done, isTrue);
        await loading;
        final reads = line.asked.length;
        if (!reports) opening.complete();
        await tester.pump(clock.lostAfter);
        expect(line.asked, hasLength(reads));
      },
    );
  }

  testWidgets('silent opening and secret downloads cannot strand startup', (
    tester,
  ) async {
    final line = _Line((_) => Completer<ByteData>().future);
    final bundle = LoadOnceBundle(line);
    var done = false;
    final loading = SkinLoader(
      bundle: bundle,
      devicePixelRatio: () => 1,
    ).prepare(skin).then((_) => done = true);
    expect(line.asked, [door]);
    await tester.pump(clock.lostAfter);
    expect(line.asked, contains(portrait.path));
    expect(done, isFalse);
    await tester.pump(clock.lostAfter);
    expect(done, isTrue);
    await loading;
  });

  testWidgets('late success and error after a stalled warm leave the '
      'replacement bytes alone', (tester) async {
    final stuck = {'a': Completer<ByteData>(), 'b': Completer<ByteData>()};
    final fresh = ByteData(1);
    var online = false;
    final line = _Line(
      (key) => online ? Future.value(fresh) : stuck[key]!.future,
    );
    final bundle = LoadOnceBundle(line);
    final release = bundle.warmTogether(stuck.keys, (key) async {
      await bundle.load(key);
      return true;
    });
    final stale = discardThisRead(bundle, 'a');
    await tester.pump(clock.lostAfter);
    bundle.load('a').ignore();
    expect(line.asked, ['a', 'b']);
    online = true;
    await tester.pump(clock.firstRetry);
    expect(line.asked, ['a', 'b', 'a', 'b']);
    stuck['a']!.completeError(StateError('late'));
    stuck['b']!.complete(ByteData(2));
    stale();
    await tester.pump(clock.maxRetry);
    for (final path in stuck.keys) {
      expect(await bundle.load(path), same(fresh));
    }
    expect(line.asked, hasLength(4));
    release();
  });

  testWidgets('no retries in the background, then all lost files resume '
      'together including a failure while hidden', (tester) async {
    final state = tester.binding.handleAppLifecycleStateChanged;
    state(ui.AppLifecycleState.resumed);
    final late = Completer<ByteData>();
    final line = _Line(
      (key) => key == 'b' ? late.future : Future.error(StateError('offline')),
    );
    final bundle = LoadOnceBundle(line);
    final release = bundle.warmTogether(['a', 'b'], (key) async {
      await bundle.load(key);
      return true;
    });
    await tester.pump();
    state(ui.AppLifecycleState.inactive);
    state(ui.AppLifecycleState.hidden);
    late.completeError(StateError('offline'));
    await tester.pump(clock.maxRetry * 3);
    bundle.load('a').ignore();
    expect(line.asked, ['a', 'b']);
    state(ui.AppLifecycleState.inactive);
    await tester.pump(clock.maxRetry);
    expect(line.asked, ['a', 'b']);
    state(ui.AppLifecycleState.resumed);
    await tester.pump();
    expect(line.asked, ['a', 'b', 'a', 'b']);
    release();
    state(ui.AppLifecycleState.inactive);
    state(ui.AppLifecycleState.resumed);
    await tester.pump(clock.maxRetry);
    expect(line.asked, hasLength(4));
  });

  testWidgets('a later failed held-width decode causes the same network '
      'requests as no hold', (tester) async {
    final bytes = (await tester.runAsync(
      () => rootBundle.load(portrait.path),
    ))!;
    const thumbnail = Size.square(10);
    final held = HeldFace.portraitBox;
    expect(
      portrait.decodeWidth(thumbnail, 1),
      isNot(portrait.decodeWidth(held, 3)),
    );

    Future<List<String>> run({required bool hold}) async {
      final line = _Line((_) async => bytes);
      final bundle = _Resize(line);
      bool? ok;
      final release = bundle.warmTogether([portrait.path], (_) async {
        final valid = await _decode(portrait.decodedFor(thumbnail, 1), bundle);
        ok = valid;
        return valid;
      });
      await untilReal(tester, () => ok != null, what: 'the shared decode');
      expect(ok, isTrue);
      imageCache
        ..clear()
        ..clearLiveImages();
      if (hold) {
        bundle.failNext = true;
        final before = discardThisRead(bundle, portrait.path);
        final result = _decode(portrait.decodedFor(held, 3), bundle);
        bool? shown;
        unawaited(result.then((value) => shown = value));
        await untilReal(
          tester,
          () => shown != null,
          what: 'the failing resize',
        );
        expect(shown, isFalse);
        before();
      }
      await tester.pump(clock.maxRetry);
      release();
      // Even after the table has gone the bytes are still good.
      discardThisRead(bundle, portrait.path)();
      expect(await bundle.load(portrait.path), same(bytes));
      return line.asked;
    }

    final control = await run(hold: false);
    expect(control, [portrait.path]);
    expect(await run(hold: true), control);
  });
}
