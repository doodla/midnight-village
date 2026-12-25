import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'every_phone_real_test.dart' show table;
import '../test/design_system/board/bold_harness.dart';

class Live extends BoldHarness {
  Live(super.me, {super.still});
  final box = ValueNotifier((1.0, 0.0));
}

Future<ByteData> px(WidgetTester t, String id) async {
  final i = await screenshot(t);
  final d = (await t.runAsync(() => i.toByteData()))!;
  final p = (await t.runAsync(
    () => i.toByteData(format: ui.ImageByteFormat.png),
  ))!;
  File('${const String.fromEnvironment('OUT')}/turn/$id.png')
    ..parent.createSync(recursive: true)
    ..writeAsBytesSync(p.buffer.asUint8List());
  i.dispose();
  return d;
}

double differ(ByteData a, ByteData b) {
  if (a.lengthInBytes != b.lengthInBytes) return 1;
  var n = 0;
  for (var i = 0; i < a.lengthInBytes; i += 4) {
    if ((a.getUint8(i) - b.getUint8(i)).abs() > 12 ||
        (a.getUint8(i + 1) - b.getUint8(i + 1)).abs() > 12 ||
        (a.getUint8(i + 2) - b.getUint8(i + 2)).abs() > 12) {
      n++;
    }
  }
  return n * 4 / a.lengthInBytes;
}

void main() {
  // from -> to: (w, h, text, notch)
  const moves = {
    'turn': [
      (390.0, 844.0, 1.0, 47.0),
      (844.0, 390.0, 1.0, 0.0),
      (390.0, 844.0, 1.0, 47.0),
    ],
    'bar': [
      (390.0, 664.0, 1.0, 0.0),
      (390.0, 745.0, 1.0, 0.0),
      (390.0, 664.0, 1.0, 0.0),
    ],
    'text': [
      (360.0, 640.0, 1.0, 0.0),
      (360.0, 640.0, 2.0, 0.0),
      (360.0, 640.0, 1.0, 0.0),
    ],
    'notch': [
      (393.0, 852.0, 1.0, 0.0),
      (393.0, 852.0, 1.0, 59.0),
      (393.0, 852.0, 1.0, 0.0),
    ],
    'fold': [
      (412.0, 915.0, 1.0, 24.0),
      (840.0, 915.0, 1.0, 24.0),
      (412.0, 915.0, 1.0, 24.0),
    ],
  };
  for (final (m, still) in [
    for (final m in moves.entries) ...[(m, true), (m, false)],
  ]) {
    testWidgets('${m.key} still $still', (t) async {
      addTearDown(t.view.reset);

      BoldHarness? live;
      final seen = <ByteData>[];
      for (final (i, (w, h, text, notch)) in m.value.indexed) {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = Size(w, h);
        final next = BoldHarness(
          table(8, true),
          still: still,
          textScale: text,
          inset: notch,
        );
        if (i == 0) {
          live = next;
          await t.pumpWidget(next.build());
        } else {
          // The same tree, told of the phone's new measures.
          await t.pumpWidget(UncontrolledSwap(live!, next).build());
        }
        if (i > 0) next.stills = 1;
        await next.unpack(t);
        await next.settle(t);
        final err = t.takeException();
        if (err != null) {
          debugPrint(
            'EXCEPTION ${m.key} step $i: ${'$err'.split('\n').take(3).join(' | ')}',
          );
        }
        seen.add(await px(t, '${m.key}-$still-$i-live'));
      }
      debugPrint(
        '${m.key} still $still: back again differs by ${(differ(seen[0], seen[2]) * 100).toStringAsFixed(2)}%',
      );
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 1));
      final (w, h, text, notch) = m.value[1];
      t.view.physicalSize = Size(w, h);
      final fresh = BoldHarness(
        table(8, true),
        still: still,
        textScale: text,
        inset: notch,
      );
      await t.pumpWidget(fresh.build());
      await fresh.unpack(t);
      await fresh.settle(t);
      debugPrint(
        '${m.key} still $still: turned beside opened there differs by ${(differ(seen[1], await px(t, '${m.key}-$still-1-fresh')) * 100).toStringAsFixed(2)}%',
      );
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 1));
    });
  }
}

class UncontrolledSwap {
  UncontrolledSwap(this.a, this.b);
  final BoldHarness a, b;
  Widget build() {
    final h = _Same(a, b);
    return h.build();
  }
}

class _Same extends BoldHarness {
  _Same(BoldHarness a, BoldHarness b)
    : _a = a,
      super(b.me, still: b.still, textScale: b.textScale, inset: b.inset);
  final BoldHarness _a;
  @override
  get container => _a.container;
  @override
  get asked => _a.asked;
}
