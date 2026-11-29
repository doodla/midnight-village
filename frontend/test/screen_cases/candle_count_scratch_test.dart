import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/primitives/clock_banner.dart';
import 'package:midnight_village/design_system/primitives/fit_line.dart';
import 'package:midnight_village/design_system/skin/dress.dart';
import 'package:midnight_village/design_system/skin/skin.dart';

import '../helpers/pump_skinned.dart';
import 'sweep_run.dart';

const _phone = Size(411.43, 784);
const _widths = [412.0, 360.0, 320.0];
const _scales = [1.0, 1.3, 1.6];
const _columns = [32.0, 44.0];

final _states = <String, List<String>>{};

(double, int) _drawn(WidgetTester tester, Finder fit) {
  final paragraph = tester.renderObject<RenderParagraph>(
    find.descendant(of: fit, matching: find.byType(RichText)),
  );
  final painter = TextPainter(
    text: paragraph.text,
    textDirection: TextDirection.ltr,
    textScaler: paragraph.textScaler,
    textAlign: paragraph.textAlign,
  )..layout(maxWidth: paragraph.size.width);
  final lines = painter.computeLineMetrics().length;
  painter.dispose();
  return (paragraph.text.style!.fontSize!, lines);
}

Future<(double, int)> _alone(
  WidgetTester tester,
  MediaQueryData media,
  FitWords widget,
  double room,
) async {
  await pumpSkinned(
    tester,
    MediaQuery(
      data: media,
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: room,
          child: FitWords(
            widget.text,
            maxLines: widget.maxLines,
            noWidow: widget.noWidow,
            style: widget.style,
          ),
        ),
      ),
    ),
  );
  return _drawn(tester, find.byType(FitWords));
}

String _f((double, int) m) => '${m.$2}L/${m.$1.toStringAsFixed(1)}';

void main() {
  for (final entry in sweptEntries()) {
    testWidgets('collect ${entry.id}', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = _phone;
      addTearDown(tester.view.reset);
      await entry.build!(tester);
      for (var i = 0; i < (entry.frames ?? 10); i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      final banner = find.byType(ClockBanner);
      if (banner.evaluate().length != 1) return;
      final title = tester.widget<ClockBanner>(banner).title;
      (_states[title] ??= []).add(entry.id);
    });
  }
  testWidgets('count', (tester) async {
    addTearDown(tester.view.reset);
    final out = StringBuffer();
    for (final MapEntry(key: title, value: ids) in _states.entries) {
      for (final width in _widths) {
        for (final scale in _scales) {
          final size = Size(width, 800);
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = size;
          await pumpSkinned(
            tester,
            MediaQuery(
              data: MediaQueryData(
                size: size,
                textScaler: TextScaler.linear(scale),
              ),
              child: DressScope(
                dress: Dress.paper,
                child: Align(
                  alignment: Alignment.topCenter,
                  child: ClockBanner(
                    title: title,
                    countdown: Countdown.held(ClockBanner.widest, share: 1),
                  ),
                ),
              ),
            ),
          );
          final fit = find.descendant(
            of: find.byType(ClockBanner),
            matching: find.byType(FitWords),
          );
          final widget = tester.widget<FitWords>(fit);
          final media = MediaQuery.of(tester.element(fit));
          final room = tester.renderObject<RenderBox>(fit).constraints.maxWidth;
          final parts = tester.element(fit).skin.parts;
          final shown = _drawn(tester, fit);
          final today = room + parts.clockCandle + parts.clockCandleGap;
          final check = await _alone(tester, media, widget, room);
          final before = await _alone(tester, media, widget, today);
          final row = [
            ids.join(' '),
            '"$title"',
            width.toInt(),
            scale,
            'today ${_f(before)} room ${today.toStringAsFixed(1)}',
          ];
          for (final column in _columns) {
            final r = today - column - parts.clockCandleGap;
            final after = await _alone(tester, media, widget, r);
            final worse = after.$2 > before.$2 || after.$1 < before.$1 - 0.001;
            row.add('col$column ${_f(after)}${worse ? ' WORSE' : ''}');
          }
          if (check != shown) row.add('MISMATCH in-banner ${_f(shown)}');
          out.writeln(row.join(' | '));
        }
      }
    }
    // ignore: avoid_print
    print('COUNT-BEGIN\n$out\nCOUNT-END');
  });
}
