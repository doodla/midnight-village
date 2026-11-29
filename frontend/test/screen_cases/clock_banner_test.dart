// Guard file: a change here needs its line in the pull request (tool/guard_edits.py).
// The one clock (the owner, 28 November 2026: "The timers up top are all
// different styles and widths"). Every state the screen sweep holds (from the
// catalogue, sweptEntries()) is pumped at the owner's phone's size and two
// text sizes, and:
// - a state the server times (its /me/ has a deadline) shows a ClockBanner;
// - no clock is drawn but the ClockBanner (every ClockTick is inside one);
// - the banner runs edge to edge from the top of the screen, and is the same
//   size on every state at a text size;
// - its box, its title's box and the rooms of its number and its candle are
//   the same with the number at its longest ("60:00") and the candle whole,
//   "9:59" and half, "4 s" and nearly out, and no number (and no candle);
// - the rooms of the number and the candle are the same on every timed
//   state at a text size;
// - no line is drawn in it; dressed up, the candle stands under the number's
//   baseline inside the paper's sides, clear of the torn edge and the pins,
//   its foot on the paper's turned foot (PaperParts.clockCandleOverhang in
//   front of it) and inside the banner's box, so it covers nothing of the
//   screen below; it burns down with the share left, and is not drawn
//   without a number: every sweep size and text size;
// - no title the catalogue shows leaves one word alone on its last line
//   where a width or a size could keep it company, nor one word alone on
//   the first of two lines where more fit: every sweep size and text size,
//   both dresses;
// - the candle costs no title a line or a size step that the banner without
//   it would not cost: every catalogue title, sweep size and text size.
import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/primitives/clock_banner.dart';
import 'package:midnight_village/design_system/primitives/countdown.dart'
    show ClockTick;
import 'package:midnight_village/design_system/primitives/fit_line.dart';
import 'package:midnight_village/design_system/primitives/paper_banner.dart';
import 'package:midnight_village/design_system/primitives/paper_pin.dart';
import 'package:midnight_village/design_system/primitives/screen_frame.dart';
import 'package:midnight_village/design_system/skin/dress.dart';
import 'package:midnight_village/design_system/skin/skin.dart';

import '../helpers/pump_skinned.dart';
import '../helpers/screen_sweep.dart';
import '../helpers/stage_clock.dart';
import 'sweep_run.dart';

const _phone = Size(411.43, 784);
const _scales = [1.0, 1.6];

/// The titles already held to the no-widow rule (each once, by the first
/// state that shows it).
final _checked = <String>{};

const _fix =
    'Fix: the screen\'s clock is ClockBanner(title:, countdown:) in '
    'ScreenFrame.topSlot and nothing else draws one; its number stands in '
    'ClockBanner.slotWidth, never its own width; its candle, never a line, '
    'stands under the number with its foot on the paper\'s, as high as '
    'PaperParts.clockCandle '
    '(frontend/lib/design_system/primitives/clock_banner.dart).';

/// The share of the stage left the banner is drawn at with [seconds]: the
/// candle whole, half and nearly out.
double? _shareAt(int? seconds) => switch (seconds) {
  null => null,
  >= 3600 => 1,
  >= 60 => 0.5,
  _ => 0.02,
};

/// What is wrong with the candle and the line of the banner on screen:
/// a thin line anywhere in it; dressed up and timed, a candle missing, its
/// head outside the paper's torn edge (the paper turned by its angle), its
/// foot off the paper's foot or out of the banner's box, in the number's
/// row or under a pin; untimed, a candle.
List<String> _candleFaults(WidgetTester tester, {required bool timed}) {
  final problems = <String>[];
  final banner = find.byType(ClockBanner);
  final box = tester.getRect(banner);
  for (final e
      in find
          .descendant(of: banner, matching: find.byType(SizedBox))
          .evaluate()) {
    final r = tester.getRect(find.byElementPredicate((x) => x == e));
    if (r.height > 0 && r.height <= Space.xs && r.width > box.width / 2) {
      problems.add(
        'a line is drawn in the ClockBanner ($r). Fix: the time left is the '
        'candle (ClockCandle), never a line',
      );
    }
  }
  final candle = find.descendant(
    of: banner,
    matching: find.byType(ClockCandle),
  );
  final dressed = DressScope.of(tester.element(banner)).isPaper;
  if (!timed || !dressed) {
    if (candle.evaluate().isNotEmpty) {
      problems.add(
        timed
            ? 'the plain ClockBanner draws a candle. Fix: only the paper '
                  'banner has one'
            : 'the ClockBanner draws a candle with no number. Fix: no '
                  'share, no candle (ClockBanner._line)',
      );
    }
    return problems;
  }
  if (candle.evaluate().length != 1) {
    return [
      ...problems,
      'the timed paper ClockBanner shows ${candle.evaluate().length} '
          'candles. Fix: one ClockCandle after the number (ClockBanner._line)',
    ];
  }
  final skin = tester.element(banner).skin;
  final parts = skin.parts;
  final shown = tester.getRect(candle);
  final paper = tester.getRect(
    find.descendant(of: banner, matching: find.byType(PaperBanner)),
  );
  final solid = paper.deflate(parts.bannerDepth);
  final turn = -parts.bannerAngle;
  Offset onPaper(Offset p) {
    final d = p - paper.center;
    return paper.center +
        Offset(
          d.dx * math.cos(turn) - d.dy * math.sin(turn),
          d.dx * math.sin(turn) + d.dy * math.cos(turn),
        );
  }

  final head = [shown.topLeft, shown.topRight];
  if (!head.every((c) => solid.contains(onPaper(c)))) {
    problems.add(
      'the candle $shown does not stand inside the paper (turned by '
      'PaperParts.bannerAngle) clear of its torn edge $solid. Fix: '
      'ClockBanner.footRoom',
    );
  }
  final foot = onPaper(shown.bottomCenter);
  final standsOn = paper.bottom + parts.clockCandleOverhang;
  if ((foot.dy - standsOn).abs() > 0.5 ||
      foot.dx < solid.left ||
      foot.dx > solid.right) {
    problems.add(
      'the candle\'s foot ${shown.bottomCenter} is not on the paper\'s foot '
      'as the paper turns (${foot.dy} on the paper, $standsOn wanted). Fix: '
      'ClockBanner.rise and ClockBanner.footRoom',
    );
  }
  if (!box.inflate(0.5).contains(shown.topLeft) ||
      !box.inflate(0.5).contains(shown.bottomRight)) {
    problems.add(
      'the candle $shown leaves the ClockBanner\'s box $box, over the screen '
      'below. Fix: the banner keeps PaperParts.clockCandleOverhang under the '
      'paper (ClockBanner._banner)',
    );
  }
  final figure = find.descendant(
    of: find.descendant(of: banner, matching: find.byType(ClockFigure)),
    matching: find.byType(RichText),
  );
  if (figure.evaluate().length == 1) {
    final paragraph = tester.renderObject<RenderParagraph>(figure);
    final painter = TextPainter(
      text: paragraph.text,
      textDirection: TextDirection.ltr,
      textScaler: paragraph.textScaler,
      maxLines: 1,
    )..layout();
    final baseline =
        tester.getTopLeft(figure).dy +
        painter.computeDistanceToActualBaseline(TextBaseline.alphabetic);
    painter.dispose();
    if (shown.top < baseline - 0.5) {
      problems.add(
        'the candle\'s top ${shown.top} is above the number\'s baseline '
        '$baseline: it stands in the number\'s row. Fix: ClockBanner.footRoom',
      );
    }
  }
  for (final pin
      in find
          .descendant(of: banner, matching: find.byType(PaperPin))
          .evaluate()) {
    final r = tester.getRect(find.byElementPredicate((x) => x == pin));
    final cast = Rect.fromLTRB(
      r.left,
      r.top,
      r.right + parts.pinDrop.dx,
      r.bottom + parts.pinDrop.dy,
    );
    if (cast.overlaps(shown)) {
      problems.add(
        'the candle $shown is under a pin $cast. Fix: the candle stands '
        'under the number (ClockBanner._line)',
      );
    }
  }
  if (shown.height != parts.clockCandle) {
    problems.add(
      'the candle is ${shown.height} high, not PaperParts.clockCandle '
      '${parts.clockCandle}: it is art, the same at every text size',
    );
  }
  return problems;
}

/// What of the screen below the candle lies on: words or a picture of the
/// screen's body or actions (a label, a name, a card, a button) under it.
List<String> _candleCovers(WidgetTester tester) {
  final banner = find.byType(ClockBanner);
  final candle = find.descendant(
    of: banner,
    matching: find.byType(ClockCandle),
  );
  final frame = find.byType(ScreenFrame);
  if (candle.evaluate().length != 1 || frame.evaluate().length != 1) {
    return const [];
  }
  final shown = tester.getRect(candle);
  final screen = tester.widget<ScreenFrame>(frame);
  final below = [
    for (final part in [screen.body, ...screen.actions])
      for (final kind in [RichText, Image])
        ...find
            .descendant(of: find.byWidget(part), matching: find.byType(kind))
            .evaluate(),
  ];
  return [
    for (final e in below)
      if (tester
          .getRect(find.byElementPredicate((x) => x == e))
          .overlaps(shown))
        'the candle $shown lies on ${_owner(e)} '
            '(${tester.getRect(find.byElementPredicate((x) => x == e))}) of the '
            'screen below. Fix: the candle stays in the banner\'s box '
            '(ClockBanner._banner)',
  ];
}

/// The top of the candle's wax, from the banner's corner.
double _waxTop(WidgetTester tester) {
  final banner = find.byType(ClockBanner);
  return tester
          .getRect(
            find.descendant(
              of: banner,
              matching: find.byKey(const ValueKey(ClockCandlePart.wax)),
            ),
          )
          .top -
      tester.getTopLeft(banner).dy;
}

/// The banner's box and its title's box, from the screen's corner.
(Rect, Rect) _boxes(WidgetTester tester, Finder banner) => (
  tester.getRect(banner),
  tester.getRect(
    find.descendant(of: banner, matching: find.byType(FitWords)).first,
  ),
);

/// The rooms the banner's clocks stand in (the number's and the candle's),
/// from the banner's corner.
List<Rect> _rooms(WidgetTester tester, Finder banner) {
  final corner = tester.getTopLeft(banner);
  return [
    for (final e
        in find
            .descendant(of: banner, matching: find.byType(ClockTick))
            .evaluate())
      tester.getRect(find.byElementPredicate((x) => x == e)).shift(-corner),
  ];
}

/// The nearest part of the app's own around [e], to name it.
String _owner(Element e) {
  const plumbing = {'Builder', 'Semantics', 'SizedBox', 'Padding', 'Align'};
  var name = '?';
  e.visitAncestorElements((a) {
    final type = a.widget.runtimeType.toString();
    final own = a.widget is StatelessWidget || a.widget is StatefulWidget;
    if (own &&
        !type.startsWith('_') &&
        a.widget is! ClockTick &&
        !plumbing.contains(type)) {
      name = type;
      return false;
    }
    return true;
  });
  return name;
}

/// What is wrong with the banner (or its absence) on the state shown.
Future<List<String>> _problems(
  WidgetTester tester,
  void Function(Size, List<Rect>) record,
) async {
  final problems = <String>[];
  final banners = find.byType(ClockBanner);
  for (final tick in find.byType(ClockTick).evaluate()) {
    final inBanner = find
        .ancestor(
          of: find.byElementPredicate((e) => e == tick),
          matching: banners,
        )
        .evaluate()
        .isNotEmpty;
    if (!inBanner) {
      problems.add(
        'a clock is drawn outside the ClockBanner (a ClockTick in '
        '${_owner(tick)})',
      );
    }
  }
  final shown = banners.evaluate().toList();
  if (shown.isEmpty) {
    if (shownDeadline() != null) {
      problems.add('the stage has a deadline and shows no ClockBanner');
    }
    return problems;
  }
  if (shown.length > 1) {
    problems.add('${shown.length} ClockBanners on one screen');
    return problems;
  }
  final (box, title) = _boxes(tester, banners);
  final rooms = _rooms(tester, banners);
  record(box.size, rooms);
  problems.addAll(_candleFaults(tester, timed: shownDeadline() != null));
  problems.addAll(_candleCovers(tester));
  if (box.top.abs() > 0.5 || (box.width - _phone.width).abs() > 0.5) {
    problems.add(
      'the ClockBanner is not edge to edge from the top: $box on a '
      '${sizeLabel(_phone)} phone',
    );
  }
  // The same banner, alone at the same width, text size and dress, with the
  // number long, short and gone: nothing moves.
  final element = shown.single;
  final widget = element.widget as ClockBanner;
  final media = MediaQuery.of(element);
  final dress = DressScope.of(element);
  final relative = title.shift(-box.topLeft);
  final waxTops = <double>[];
  for (final seconds in <int?>[3600, 599, 4, null]) {
    await pumpSkinned(
      tester,
      MediaQuery(
        data: media,
        child: DressScope(
          dress: dress,
          child: Align(
            alignment: Alignment.topCenter,
            child: SizedBox(
              width: box.width,
              child: ClockBanner(
                title: widget.title,
                countdown: seconds == null
                    ? null
                    : Countdown.held(seconds, share: _shareAt(seconds)),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(Motion.settle);
    final (alone, aloneTitle) = _boxes(tester, find.byType(ClockBanner));
    final label = seconds == null
        ? 'no number'
        : '${ClockBanner.format(seconds)} and the candle at ${_shareAt(seconds)}';
    problems.addAll([
      for (final fault in _candleFaults(tester, timed: seconds != null))
        '$fault, with $label',
    ]);
    if (seconds != null && dress.isPaper) waxTops.add(_waxTop(tester));
    if (alone.size != box.size) {
      problems.add(
        'the ClockBanner is ${alone.size} with $label, ${box.size} as shown',
      );
    }
    final aloneRooms = _rooms(tester, find.byType(ClockBanner));
    if ('$aloneRooms' != '$rooms') {
      problems.add(
        'the ClockBanner\'s number moves or changes width: $aloneRooms '
        'with $label, $rooms as shown',
      );
    }
    if (aloneTitle.shift(-alone.topLeft) != relative) {
      problems.add(
        'the ClockBanner\'s title moves: ${aloneTitle.shift(-alone.topLeft)} '
        'with $label, $relative as shown',
      );
    }
  }
  for (var i = 1; i < waxTops.length; i++) {
    if (waxTops[i] <= waxTops[i - 1]) {
      problems.add(
        'the candle does not burn down as the share left falls: its wax '
        'tops are $waxTops at the candle whole, half and nearly out. Fix: '
        'ClockCandle.waxScale',
      );
      break;
    }
  }
  return problems;
}

/// What is wrong with the banner's title as drawn: a word alone on its last
/// line where a width or a size FitWords may take (down to 0.8) keeps it
/// company, asked of the painter as the widget asks it; or one word alone on
/// the first of two lines where a break with more words above fits.
String? _titleFault(WidgetTester tester) {
  final fit = find.byType(FitWords);
  final widget = tester.widget<FitWords>(fit);
  final room = tester.renderObject<RenderBox>(fit).constraints.maxWidth;
  final paragraph = tester.renderObject<RenderParagraph>(
    find.descendant(of: fit, matching: find.byType(RichText)),
  );
  final text = paragraph.text.toPlainText();
  final drawn = paragraph.text.style!;
  final full = widget.style.fontSize!;
  final spacing = (drawn.letterSpacing ?? 0) / (drawn.fontSize! / full);
  final scaler = paragraph.textScaler;
  TextPainter at(double f, String words, double width) => TextPainter(
    text: TextSpan(
      text: words,
      style: drawn.copyWith(fontSize: full * f, letterSpacing: spacing * f),
    ),
    textDirection: TextDirection.ltr,
    textScaler: scaler,
    textAlign: paragraph.textAlign,
  )..layout(maxWidth: width);
  double wide(double f, String words) {
    final p = at(f, words, double.infinity);
    final w = p.width;
    p.dispose();
    return w;
  }

  final words = text.split(RegExp(r'\s+'));
  final shown = at(drawn.fontSize! / full, text, paragraph.size.width);
  final lines = shown.computeLineMetrics();
  final second = lines.length < 2
      ? text.length
      : shown
            .getPositionForOffset(
              Offset(0, lines.last.baseline - lines.last.ascent / 2),
            )
            .offset;
  final alone = FitWords.endsAlone(shown);
  shown.dispose();
  final atFull = full * scaler.scale(1);
  final least = atFull > widget.floor ? widget.floor / atFull : 1.0;
  if (alone) {
    for (var f = 1.0; f >= 0.8 - 0.001; f -= 0.01) {
      if (f < least) break;
      if (words.any((w) => wide(f, w) > room)) continue;
      final p = at(f, text, room);
      final count = p.computeLineMetrics().length;
      p.layout(
        maxWidth: math.min(room, FitWords.widowFreeWidth(p, room) + 0.1),
      );
      final kept = !FitWords.endsAlone(p);
      p.dispose();
      if (kept && count <= (widget.maxLines ?? count)) {
        return 'ends on "${text.substring(second).trim()}" alone, where '
            '${(f * 100).round()}% of its size keeps it company';
      }
    }
  }
  final first = text.substring(0, second).trim();
  if (lines.length == 2 && !first.contains(' ') && words.length > 2) {
    final f = drawn.fontSize! / full;
    for (var k = 2; k < words.length; k++) {
      final above = words.take(k).join(' ');
      final below = words.skip(k).join(' ');
      if (wide(f, above) <= room && wide(f, below) <= room) {
        return 'leaves "$first" alone on its first line, where '
            '"$above / $below" fits';
      }
    }
  }
  return null;
}

/// The size and the number of lines [fit]'s words are drawn at.
(double, int) _drawnTitle(WidgetTester tester, Finder fit) {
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

/// What the candle costs the title of the paper banner on screen: a line or
/// a smaller size than the same title gets in the banner without it, its
/// right padding the same as its left and nothing after the number's slot.
Future<String?> _candleCost(WidgetTester tester) async {
  final banner = find.byType(ClockBanner);
  final fit = find.descendant(of: banner, matching: find.byType(FitWords));
  final widget = tester.widget<FitWords>(fit);
  final media = MediaQuery.of(tester.element(fit));
  final paper = tester.getRect(
    find.descendant(of: banner, matching: find.byType(PaperBanner)),
  );
  final title = tester.getRect(fit);
  final room = tester.renderObject<RenderBox>(fit).constraints.maxWidth;
  final number = tester.getRect(
    find.descendant(of: banner, matching: find.byType(ClockTick)).first,
  );
  final padding = title.left - paper.left;
  final without =
      paper.width - 2 * padding - (number.right - title.left - room);
  final (size, lines) = _drawnTitle(tester, fit);
  await pumpSkinned(
    tester,
    MediaQuery(
      data: media,
      child: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: without,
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
  final (sizeWithout, linesWithout) = _drawnTitle(
    tester,
    find.byType(FitWords),
  );
  if (lines <= linesWithout && size >= sizeWithout - 0.001) return null;
  return 'is drawn at ${size.toStringAsFixed(1)} on $lines lines with the '
      'candle, ${sizeWithout.toStringAsFixed(1)} on $linesWithout without '
      '(its room $room, ${without.toStringAsFixed(1)} without)';
}

/// Where [title] breaks badly on its banner, where its candle leaves the
/// paper or a line is drawn, and where the candle costs it a line or a size:
/// at every sweep size and text size, in both dresses, the number at its
/// longest and the candle whole.
Future<List<String>> _widows(WidgetTester tester, String title) async {
  final problems = <String>[];
  for (final size in sweepSizes) {
    for (final scale in sweepScales) {
      for (final dress in Dress.values) {
        tester.view.physicalSize = size;
        await pumpSkinned(
          tester,
          MediaQuery(
            data: MediaQueryData(
              size: size,
              textScaler: TextScaler.linear(scale),
            ),
            child: DressScope(
              dress: dress,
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
        if (_titleFault(tester) case final fault?) {
          problems.add(
            '"$title" $fault, at ${sizeLabel(size)}, text x$scale, '
            '${dress.name}. Fix: FitWords(noWidow: true) keeps the last word '
            'company where a width or a size can, else keeps the natural '
            'break (frontend/lib/design_system/primitives/fit_line.dart)',
          );
        }
        problems.addAll([
          for (final fault in _candleFaults(tester, timed: true))
            '"$title" at ${sizeLabel(size)}, text x$scale, ${dress.name}: '
                '$fault',
        ]);
        if (dress.isPaper) {
          if (await _candleCost(tester) case final cost?) {
            problems.add(
              '"$title" $cost, at ${sizeLabel(size)}, text x$scale: the '
              'candle costs it a line or a size step. Fix: the candle stands '
              'under the number, never in the title\'s room '
              '(ClockBanner._line, PaperParts.clockCandle)',
            );
          }
        }
      }
    }
  }
  return problems;
}

void main() {
  for (final scale in _scales) {
    final sizes = <String, Size>{};
    final roomsOf = <String, String>{};
    for (final entry in sweptEntries()) {
      testWidgets('${entry.id} (text x$scale): its clock is the one banner', (
        tester,
      ) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = _phone;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await entry.build!(tester);
        for (var i = 0; i < (entry.frames ?? 10); i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        final problems = await _problems(tester, (size, rooms) {
          sizes[entry.id] = size;
          if (shownDeadline() != null) roomsOf[entry.id] = '$rooms';
        });
        final banner = find.byType(ClockBanner);
        if (banner.evaluate().length == 1) {
          final title = tester.widget<ClockBanner>(banner).title;
          if (_checked.add(title)) {
            problems.addAll(await _widows(tester, title));
          }
        }
        expect(problems, isEmpty, reason: '${entry.id}: ClockBanner. $_fix');
      });
    }
    test('every timed screen\'s ClockBanner is one size (text x$scale)', () {
      expect(sizes, isNotEmpty, reason: 'no state drew a ClockBanner');
      final kinds = sizes.values.toSet();
      expect(
        kinds,
        hasLength(1),
        reason:
            'ClockBanner sizes differ between screens: '
            '${[for (final MapEntry(:key, :value) in sizes.entries) '$key $value'].join(', ')}. '
            '$_fix',
      );
      expect(
        roomsOf.values.toSet(),
        hasLength(1),
        reason:
            'the ClockBanner\'s number and candle stand in different rooms '
            'on different screens: '
            '${[for (final MapEntry(:key, :value) in roomsOf.entries) '$key $value'].join(', ')}. '
            '$_fix',
      );
    });
  }
}
