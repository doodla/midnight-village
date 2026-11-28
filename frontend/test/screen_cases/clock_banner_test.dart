// Guard file: a change here needs its line in the pull request (tool/guard_edits.py).
// The one clock (the owner, 28 November 2026: "The timers up top are all
// different styles and widths"). Every state the screen sweep holds (from the
// catalogue, sweptEntries()) is pumped at the owner's phone's size and two
// text sizes, and:
// - a state the server times (its /me/ has a deadline) shows a ClockBanner;
// - no clock is drawn but the ClockBanner (every ClockTick is inside one);
// - the banner runs edge to edge from the top of the screen, and is the same
//   size on every state at a text size;
// - its box and its title's box are the same with the number at its longest
//   ("60:00"), "9:59", "4 s" and none;
// - no title the catalogue shows leaves one word alone on its last line, at
//   every sweep size and text size, in both dresses.
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/primitives/clock_banner.dart';
import 'package:midnight_village/design_system/primitives/countdown.dart'
    show ClockTick;
import 'package:midnight_village/design_system/primitives/fit_line.dart';
import 'package:midnight_village/design_system/skin/dress.dart';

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
    'ClockBanner.slotWidth, never its own width '
    '(frontend/test/screen_cases/clock_banner_test.dart).';

/// The banner's box and its title's box, from the screen's corner.
(Rect, Rect) _boxes(WidgetTester tester, Finder banner) => (
  tester.getRect(banner),
  tester.getRect(
    find.descendant(of: banner, matching: find.byType(FitWords)).first,
  ),
);

/// The rooms the banner's clocks stand in (the number's and the bar's),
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
  void Function(Size) record,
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
  record(box.size);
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
  final rooms = _rooms(tester, banners);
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
                countdown: seconds == null ? null : Countdown.held(seconds),
              ),
            ),
          ),
        ),
      ),
    );
    final (alone, aloneTitle) = _boxes(tester, find.byType(ClockBanner));
    final label = seconds == null ? 'no number' : ClockBanner.format(seconds);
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
  return problems;
}

/// The banner's title as laid out ends on one word alone.
String? _widow(WidgetTester tester) {
  final words = find.descendant(
    of: find.byType(FitWords),
    matching: find.byType(RichText),
  );
  final paragraph = tester.renderObject<RenderParagraph>(words);
  final text = paragraph.text.toPlainText();
  // The first character of the last line, at its start.
  final last = paragraph
      .getPositionForOffset(Offset(0, paragraph.size.height - 1))
      .offset;
  if (last == 0) return null;
  final line = text.substring(last).trim();
  return line.contains(' ') ? null : line;
}

/// Where [title] leaves a word alone on its banner's last line: at every
/// sweep size and text size, in both dresses.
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
                child: ClockBanner(title: title, countdown: null),
              ),
            ),
          ),
        );
        if (_widow(tester) case final word?) {
          problems.add(
            '"$title" ends on "$word" alone at ${sizeLabel(size)}, text '
            'x$scale, ${dress.name}. Fix: FitWords(noWidow: true) keeps a '
            'word company on the last line '
            '(frontend/lib/design_system/primitives/fit_line.dart)',
          );
        }
      }
    }
  }
  return problems;
}

void main() {
  for (final scale in _scales) {
    final sizes = <String, Size>{};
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
        final problems = await _problems(
          tester,
          (size) => sizes[entry.id] = size,
        );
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
    });
  }
}
