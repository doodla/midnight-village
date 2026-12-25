import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/board/board_places.dart';
import 'package:midnight_village/design_system/board/board_sign.dart';
import '../test/helpers/pump_skinned.dart';
import 'every_phone_bench_test.dart' show sets;

void main() => testWidgets('center', (t) async {
  final skin = skinsUnderTest.values.first;
  for (final (what, w, h, i) in [
    ('SE1 Safari', 320.0, 454.0, 0.0),
    ('small Android bars', 320.0, 508.0, 0.0),
    ('SE1 home screen', 320.0, 548.0, 0.0),
    ('360x560', 360.0, 560.0, 0.0),
    ('360x640', 360.0, 640.0, 0.0),
    ('360x640 status', 360.0, 640.0, 24.0),
    ('SE2 Safari', 375.0, 553.0, 0.0),
    ('SE2 app', 375.0, 667.0, 20.0),
    ('X Safari', 375.0, 635.0, 0.0),
    ('14 Safari', 390.0, 664.0, 0.0),
    ('412x732', 412.0, 732.0, 24.0),
  ]) {
    for (final text in [1.0, 2.0]) {
      final out = <String>[];
      for (final s in ['short', 'usual', 'long']) {
        for (var n = 6; n <= 10; n++) {
          final here = [...sets[s]!.take(n - 1), 'You'];
          final l = BoardName.longest(here, skin);
          final p = BoardPlaces(
            size: Size(w, h),
            friends: n,
            textScale: text,
            longestName: l.whole,
            longestLine: l.line,
            inset: i,
          );
          final c = p.centerAt(1);
          final hid = c.intersect(p.centerSign);
          final part = hid.height > 0 ? hid.height / c.height : 0;
          final touch = p.touchCenter(1);
          if (!p.centerSeen || touch.width < 44 || touch.height < 44) {
            out.add(
              '$s$n: card ${c.width.round()}x${c.height.round()} hid ${(part * 100).round()}% touch ${touch.width.round()}x${touch.height.round()}',
            );
          }
        }
      }
      debugPrint(
        '$what ${w.round()}x${h.round()} notch $i text $text: ${out.isEmpty ? 'fine' : out.join('; ')}',
      );
    }
  }
});
