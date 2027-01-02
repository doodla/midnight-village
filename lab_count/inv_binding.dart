import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/inv_canvas.dart';

class Inv extends AutomatedTestWidgetsFlutterBinding {
  @override
  ui.PictureRecorder createPictureRecorder() => invOn ? invRecorder() : super.createPictureRecorder();
  @override
  Canvas createCanvas(ui.PictureRecorder r) => r is InvRecorder ? invCanvas(r) : super.createCanvas(r);

  Map<ui.Picture, String> _before = {};

  /// owner -> [commands, points, standing commands, standing points, layers]
  (Map<String, List<num>>, List<String>) read() {
    final out = <String, List<num>>{};
    final now = <ui.Picture, String>{};
    final marks = <String>[];
    void dig(Layer l, Matrix4 to, bool faded) {
      if (l is PictureLayer && l.picture != null) {
        final at = to.storage.map((v) => v.toStringAsFixed(4)).join(',');
        final still = _before[l.picture!] == at;
        now[l.picture!] = at;
        final said = invOps[l.picture!];
        if (said == null) {
          (out['(unread)'] ??= [0, 0, 0, 0])[0]++;
          return;
        }
        for (final op in said) {
          if (op.kind == '') continue;
          final v = out['${op.at} | ${op.kind}'] ??= [0, 0, 0, 0];
          v[0]++;
          v[1] += op.points;
          if (still) {
            v[2]++;
            v[3] += op.points;
          }
        }
        if (said.any((o) => o.at.startsWith('WaitingMark'))) {
          final s = to.storage;
          marks.add('${s[0].toStringAsFixed(4)} ${s[1].toStringAsFixed(4)} ${s[12].toStringAsFixed(3)} ${s[13].toStringAsFixed(3)} ${faded ? 'fading' : ''} ${identityHashCode(l.picture)} $still');
        }
        return;
      }
      if (l is! ContainerLayer) return;
      if (l is OpacityLayer && l.alpha == 0) return;
      for (var k = l.firstChild; k != null; k = k.nextSibling) {
        final m = to.clone();
        l.applyTransform(k, m);
        dig(k, m, faded || l is OpacityLayer && l.alpha! < 255);
      }
    }

    dig(renderViews.first.debugLayer!, Matrix4.identity(), false);
    _before = now;
    return (out, marks);
  }
}
