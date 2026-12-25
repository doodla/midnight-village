import 'dart:math' as math;
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/board/board_places.dart';
import 'package:midnight_village/design_system/board/board_sign.dart';
import 'package:midnight_village/design_system/board/bold_night.dart';
import 'package:midnight_village/design_system/faces/face_content.dart';
import '../test/design_system/board/bold_harness.dart';
import '../test/helpers/pump_skinned.dart';
import '../test/helpers/sheet/sheet_data.dart';

const long = [
  'Christopherina Woods',
  'Maximiliano Wormwood',
  'Wilhelmina Thornbury',
  'Bartholomew Longname',
  'Rosalind Fairweather',
  'Philippa Ravenscroft',
  'Wolfgang Hammerstein',
  'Penelope Butterworth',
  'Montgomery Whitlock',
  'Anastasia Whitcombe',
];
Map<String, dynamic> table(int n, bool longs) {
  final me = tenLong(recordedMe('me_choose_prompt_seer'));
  final ps = (me['players'] as List)
      .cast<Map<String, dynamic>>()
      .take(n)
      .toList();
  if (longs) {
    for (var i = 0; i < n; i++) {
      ps[i]['display_name'] = long[i];
    }
  }
  me['players'] = ps;
  return me;
}

void main() {
  testWidgets('real', (t) async {
    final skin = skinsUnderTest.values.first;
    debugPrint('MOON by phone, notch');
    for (final (w, h, i) in [
      (390.0, 844.0, 47.0),
      (393.0, 852.0, 59.0),
      (375.0, 812.0, 50.0),
      (375.0, 812.0, 44.0),
      (402.0, 874.0, 62.0),
      (430.0, 932.0, 59.0),
      (440.0, 956.0, 62.0),
      (375.0, 667.0, 20.0),
      (320.0, 568.0, 20.0),
      (360.0, 640.0, 24.0),
      (360.0, 780.0, 24.0),
      (360.0, 800.0, 32.0),
      (412.0, 915.0, 40.0),
      (412.0, 732.0, 24.0),
      (390.0, 664.0, 0.0),
      (375.0, 553.0, 0.0),
      (320.0, 454.0, 0.0),
      (360.0, 640.0, 0.0),
      (360.0, 720.0, 0.0),
      (360.0, 721.0, 0.0),
    ]) {
      final p = BoardPlaces(size: Size(w, h), friends: 8, inset: i);
      debugPrint(
        '  $w x $h notch $i: moon ${p.moon.height.toStringAsFixed(0)} high, beside ${p.moonBeside}, title at most ${p.titleWidest.toStringAsFixed(0)}, title foot ${p.titleFoot.toStringAsFixed(0)}, cloth from ${p.top.toStringAsFixed(0)}',
      );
    }
    var gapWorst = 99.0;
    var over = 0.0;
    String? a, b;
    for (final w in [360.0, 375.0, 390.0, 393.0, 412.0, 430.0]) {
      for (final h in [
        553.0,
        640.0,
        664.0,
        700.0,
        760.0,
        844.0,
        852.0,
        915.0,
      ]) {
        for (var n = 5; n <= 10; n++) {
          for (final text in [1.0, 2.0]) {
            final here = [...long.take(n - 1), 'You'];
            final l = BoardName.longest(here, skin);
            final p = BoardPlaces(
              size: Size(w, h),
              friends: n,
              textScale: text,
              longestName: l.whole,
              longestLine: l.line,
            );
            final names = [
              for (final x in here) BoardName.of(x, skin, p.names),
            ];
            final signs = [
              for (var i = 0; i < n; i++) p.signAt(i, names[i].width),
            ];
            for (var i = 0; i < n; i++) {
              final x = signs[i].intersect(p.centerSign);
              if (x.width > 0 &&
                  x.height > 0 &&
                  math.min(x.width, x.height) > over) {
                over = math.min(x.width, x.height);
                a = '$w x $h n$n text $text ${here[i]} lies ${x.width.toStringAsFixed(1)} x ${x.height.toStringAsFixed(1)} on Center; planned ${p.names.widest.toStringAsFixed(0)} drawn ${names[i].width}';
              }
              for (var j = i + 1; j < n; j++) {
                final v =
                    math.min(signs[i].bottom, signs[j].bottom) -
                    math.max(signs[i].top, signs[j].top);
                if (v <= 0) continue;
                final g =
                    math.max(signs[i].left, signs[j].left) -
                    math.min(signs[i].right, signs[j].right);
                if (g < gapWorst) {
                  gapWorst = g;
                  b = '$w x $h n$n text $text ${here[i]} / ${here[j]} gap ${g.toStringAsFixed(1)}';
                }
              }
            }
          }
        }
      }
    }
    debugPrint('WORST on Center: $a\nWORST gap: $b');
  });
  for (final (w, h) in [
    (320.0, 454.0),
    (360.0, 640.0),
    (375.0, 553.0),
    (390.0, 844.0),
    (393.0, 852.0),
  ]) {
    for (final text in [1.0, 1.3, 2.0]) {
      testWidgets('title $w $h $text', (t) async {
        final me = table(10, false);
        final b = BoldHarness(
          me,
          still: true,
          textScale: text,
          inset: h > 800 ? 47 : 0,
        );
        {
          t.view.padding = FakeViewPadding(top: h > 800 ? 47 * 2 : 0);
        }
        await b.pump(t, size: Size(w, h), ratio: 2);
        await b.settle(t);
        final s = t.widget<BoardTitle>(find.byType(BoardTitle));
        final e = t.element(find.byType(BoardTitle));
        final out = <String>[];
        for (final title in {for (final k in NightPrompt.values) k.title}) {
          late Widget built;
          built = (BoardTitle(
            places: s.places,
            title: title,
            countdown: s.countdown,
          )).build(e);
          final texts = <Text>[];
          void walk(Widget x) {
            if (x is Text) texts.add(x);
            if (x is SingleChildRenderObjectWidget && x.child != null) {
              walk(x.child!);
            }
            if (x is ProxyWidget) walk(x.child);
            if (x is MultiChildRenderObjectWidget) x.children.forEach(walk);
            if (x is Center) {}
          }

          walk(built);
          out.add(
            '"$title" ${texts.isEmpty ? '?' : '${texts.first.style!.fontSize!.toStringAsFixed(1)}/${texts.first.maxLines}'}',
          );
        }
        debugPrint('TITLES $w x $h text $text: ${out.join(', ')}');
      });
    }
  }
  for (final (w, h, n, text, longs, pad, open) in const [
    (390.0, 844.0, 4, 1.0, false, 47.0, false),
    (412.0, 760.0, 5, 1.0, false, 0.0, false),
    (360.0, 740.0, 4, 1.0, false, 24.0, false),
    (390.0, 844.0, 10, 1.0, true, 47.0, false),
    (393.0, 760.0, 9, 1.0, true, 0.0, false),
    (430.0, 932.0, 10, 1.0, true, 59.0, false),
    (375.0, 553.0, 10, 1.0, true, 0.0, false),
    (375.0, 553.0, 10, 2.0, true, 0.0, false),
    (360.0, 640.0, 10, 2.0, true, 24.0, false),
    (320.0, 454.0, 10, 1.0, true, 0.0, false),
    (320.0, 454.0, 10, 2.0, true, 0.0, false),
    (320.0, 454.0, 10, 2.0, false, 0.0, true),
    (375.0, 667.0, 7, 1.0, true, 20.0, false),
  ]) {
    final id =
        '${w.round()}x${h.round()}-$n-t$text-${longs ? 'long' : 'mixed'}-p${pad.round()}${open ? '-open' : ''}';
    testWidgets(id, (t) async {
      debugDisableShadows = false;
      t.view.padding = FakeViewPadding(top: pad * 2);
      addTearDown(t.view.reset);
      final b = BoldHarness(
        table(n, longs),
        textScale: text,
        still: true,
        inset: pad,
      );
      await b.pump(t, size: Size(w, h), ratio: 2);
      await b.settle(t);
      TestGesture? g;
      if (open) {
        g = await t.startGesture(t.getCenter(find.byKey(BoldNight.ownKey)));
        for (var i = 0; i < 3; i++) {
          await t.pump(const Duration(milliseconds: 700));
        }
      }
      final image = await screenshot(t);
      final png = await t.runAsync(
        () => image.toByteData(format: ui.ImageByteFormat.png),
      );
      File('${const String.fromEnvironment('OUT')}/r/$id.png')
        ..parent.createSync(recursive: true)
        ..writeAsBytesSync(png!.buffer.asUint8List());
      image.dispose();
      await g?.up();
      await b.settle(t);
      debugDisableShadows = true;
    });
  }
}
