import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/layout/set_words.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/design_system/primitives/deck_pile.dart';
import 'package:midnight_village/design_system/primitives/fit_line.dart';
import 'package:midnight_village/design_system/primitives/name_tag.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/primitives/sliced_art.dart';
import 'package:midnight_village/design_system/skin/skin_id.dart';

import '../../helpers/lib_scan.dart';
import '../../helpers/pump_skinned.dart';

// Setting words out is the dearest part of a new screen's first frame, so the
// same words are measured once and the answer kept (SetWords).

/// A phone's text size that counts the paragraphs built to be measured, by
/// their words' style, leaving out the ones a text on screen builds to draw.
class _Counting extends TextScaler {
  _Counting(this._factor);

  final double _factor;
  final _measured = <double>[];

  /// How many since last asked.
  int take() {
    final count = _measured.length;
    _measured.clear();
    return count;
  }

  @override
  double scale(double fontSize) {
    final asked = '${StackTrace.current}';
    if (asked.contains('TextPainter._createParagraph') &&
        !asked.contains('RenderParagraph')) {
      _measured.add(fontSize);
    }
    return fontSize * _factor;
  }

  @override
  double get textScaleFactor => _factor;
}

/// Code that sets out words for itself, however it comes by the painter.
final _setsOut = RegExp(
  r'\b(?:TextPainter|ParagraphBuilder|RenderParagraph)'
  r'(?:(?:\.compute\w+)?\(|\.new\b)'
  r'|\b(?:extends|implements)\s+(?:\w+\.)?'
  r'(?:TextPainter|ParagraphBuilder|RenderParagraph)\b',
);

const _style = TextStyle(fontSize: 20, fontFamily: 'Nunito');

SetWords _words(
  String text, {
  TextStyle style = _style,
  double scale = 1,
  TextDirection direction = TextDirection.ltr,
  TextAlign align = TextAlign.start,
  int? maxLines,
}) => SetWords(
  TextSpan(text: text, style: style),
  scaler: TextScaler.linear(scale),
  direction: direction,
  align: align,
  maxLines: maxLines,
);

void main() {
  final type = SkinId.fallback.skin.typography;

  setUp(KeptMeasures.clear);
  tearDown(() => KeptMeasures.onMeasure = null);

  group('the same words in a change of screens', () {
    for (final size in [1.0, 1.3, 1.6]) {
      testWidgets('are measured once, text at $size', (tester) async {
        final scaler = _Counting(size);
        Future<void> show(String key) => pumpSkinned(
          tester,
          MediaQuery(
            data: MediaQueryData(textScaler: scaler),
            child: SingleChildScrollView(
              key: ValueKey(key),
              child: Column(
                children: [
                  SizedBox(
                    width: 120,
                    child: FitWords(
                      'The village wakes',
                      style: type.screenTitle,
                      maxLines: 2,
                      noWidow: true,
                    ),
                  ),
                  SizedBox(
                    width: 90,
                    child: FitLine('Practice player', style: type.name),
                  ),
                  const NameTag(name: 'Maximilian', token: null, size: 40),
                  DeckPile(
                    role: RoleId.troublemaker,
                    label: 'Troublemaker',
                    count: 1,
                    portraitWidth: 40,
                    stripHeight: 24,
                  ),
                  SizedBox(
                    width: 200,
                    child: PrimaryButton(
                      label: VoteCopy.voteFor.fill({'name': 'Maximilian'}),
                      detail: '1 of 5 voted',
                      roomForDetail: true,
                      againNames: true,
                      onPressed: () {},
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
        await show('the screen before');
        expect(scaler.take(), isPositive);
        await show('the screen after');
        expect(scaler.take(), 0);
      });
    }
  });

  test('only what is drawn, or kept by SetWords, sets out its own words', () {
    // How many painters each file may make for itself, and why.
    const own = {
      // The one place that measures, and keeps the answer.
      'lib/design_system/layout/set_words.dart': 1,
      // Paints its letters with the painters it lays out.
      'lib/design_system/primitives/cut_title.dart': 2,
      // Tries smaller sizes inside one kept answer.
      'lib/design_system/primitives/fit_line.dart': 1,
      // Paints one word once, to have their effect built.
      'lib/design_system/primitives/small_picture.dart': 1,
    };
    expect(
      {
        for (final file in libFiles())
          if (_setsOut.allMatches(file.code).length case final n when n > 0)
            file.path: n,
      },
      own,
      reason: 'measure with SetWords, which keeps it',
    );
  });

  for (final code in [
    'final p = TextPainter(text: span);',
    'TextPainter.computeWidth(text: span)',
    'spans.map(TextPainter.new)',
    'TextPainter.new(text: span)',
    'class Mine extends TextPainter {',
    'class Mine extends painting.TextPainter {',
    'final b = ui.ParagraphBuilder(style);',
    'styles.map(ui.ParagraphBuilder.new)',
    'final r = RenderParagraph(span, textDirection: way);',
    'class Mine extends RenderParagraph {',
  ]) {
    test('words set out by `$code` are seen', () {
      expect(_setsOut.allMatches(code), hasLength(1));
    });
  }

  test('a painter only named sets out nothing', () {
    expect(_setsOut.hasMatch('void measure(TextPainter painter) {}'), isFalse);
  });

  group('fitted words', () {
    /// The size [words] are drawn at in [room], and the width they take.
    Future<({double size, double width})> drawn(
      WidgetTester tester,
      FitWords words,
      double room, {
      double scale = 1,
    }) async {
      await pumpSkinned(
        tester,
        MediaQuery(
          data: MediaQueryData(textScaler: TextScaler.linear(scale)),
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(width: room, child: words),
          ),
        ),
      );
      final text = tester.renderObject<RenderParagraph>(
        find.descendant(
          of: find.byType(FitWords),
          matching: find.byType(RichText),
        ),
      );
      return (size: text.text.style!.fontSize!, width: text.size.width);
    }

    /// The lines [text] is drawn in, left to right.
    List<String> drawnLines(WidgetTester tester, String text) {
      final paragraph = tester.renderObject<RenderParagraph>(
        find.descendant(
          of: find.byType(FitWords),
          matching: find.byType(RichText),
        ),
      );
      final lines = <double, String>{};
      for (var i = 0; i < text.length; i++) {
        final top = paragraph
            .getOffsetForCaret(TextPosition(offset: i), Rect.zero)
            .dy;
        lines.update(top, (line) => line + text[i], ifAbsent: () => text[i]);
      }
      return [for (final line in lines.values) line.trim()];
    }

    /// Whether no line of [lines] starts inside a word of [text].
    bool whole(List<String> lines, String text) => lines.join(' ') == text;

    double widest(String text, TextStyle style, double scale) => text
        .split(' ')
        .map((word) => _words(word, style: style, scale: scale).width)
        .reduce(math.max);

    for (final (what, text, style, scale) in [
      (
        'beside words that run right to left',
        'Danשלום אבגדהוזחטי Troublemaker',
        type.name,
        1.0,
      ),
      ('whose last letter leans over', 'MatthewW Al', type.screenTitle, 2.0),
    ]) {
      testWidgets('never break a word $what', (tester) async {
        final word = widest(text, style, scale);
        for (final under in [0.25, 1.0, 3.0, 6.0, 12.0]) {
          final set = await drawn(
            tester,
            FitWords(text, style: style),
            word - under,
            scale: scale,
          );
          expect(
            set.size,
            closeTo(style.fontSize! * (word - under) / word * 0.99, 0.001),
            reason: '$under under the widest word',
          );
        }
      });
    }

    for (final (style, called) in [
      (type.name, 'a name'),
      (type.screenTitle, 'a title'),
    ]) {
      for (final scale in [1.0, 1.3, 1.6]) {
        testWidgets('are drawn whole where a letter stands off the space, '
            '$called at $scale', (tester) async {
          for (final text in ['Danieľ Mason', 'Kráľ Jo', 'Naď Jo']) {
            final word = widest(text, style, scale);
            for (final under in [-1.0, 0.25, 1.0, 3.0, 6.0]) {
              final room = word - under;
              Future<List<String>> linesAt(
                TextStyle style,
                bool noWidow,
              ) async {
                await drawn(
                  tester,
                  FitWords(text, style: style, noWidow: noWidow),
                  room,
                  scale: scale,
                );
                return drawnLines(tester, text);
              }

              final least = style.copyWith(
                fontSize: ReadingFloor.caption / scale,
              );
              final fits = whole(await linesAt(least, false), text);
              for (final noWidow in [false, true]) {
                final lines = await linesAt(style, noWidow);
                expect(
                  whole(lines, text),
                  fits,
                  reason:
                      '$lines, $under under the widest word, noWidow $noWidow'
                      '${fits ? '' : ' (no size over the floor fits)'}',
                );
              }
              if (under <= 3) {
                expect(fits, isTrue, reason: '$text, $under under');
              }
            }
          }
        });
      }
    }

    testWidgets('take the height a button keeps for them', (tester) async {
      for (final text in ['Cleo', 'Vote for Maximilian', 'Danieľ Mason']) {
        for (final room in [40.0, 90.0, 300.0]) {
          for (final scale in [1.0, 1.6]) {
            await drawn(
              tester,
              FitWords(text, style: type.buttonLabel, maxLines: 2),
              room,
              scale: scale,
            );
            final words = find.byType(FitWords);
            expect(
              FitWords.heightOf(
                tester.element(words),
                text,
                style: type.buttonLabel,
                width: room,
                maxLines: 2,
              ),
              tester.getSize(words).height,
              reason: '$text in $room at $scale',
            );
          }
        }
      }
    });

    testWidgets('never break one in a crowd of both ways', (tester) async {
      const text = 'abcאבגדהו שלום a Al Troublemaker Wa דן';
      final set = await drawn(
        tester,
        FitWords(text, style: type.heading, noWidow: true),
        131.8,
        scale: 1.3,
      );
      expect(
        widest(text, type.heading.copyWith(fontSize: set.size), 1.3),
        lessThanOrEqualTo(131.8),
      );
    });

    for (final (what, room, one, other) in [
      (
        'most lines',
        120.0,
        FitWords('The village wakes', style: type.screenTitle),
        FitWords('The village wakes', style: type.screenTitle, maxLines: 1),
      ),
      (
        'rule for a word alone',
        190.0,
        FitWords('Mina and Jo were asleep', style: type.screenTitle),
        FitWords(
          'Mina and Jo were asleep',
          style: type.screenTitle,
          noWidow: true,
        ),
      ),
      (
        'least size',
        60.0,
        FitWords('Troublemaker', style: type.name),
        FitWords('Troublemaker', style: type.name, floor: 6),
      ),
    ]) {
      testWidgets('are fitted anew for another $what', (tester) async {
        final first = await drawn(tester, one, room);
        final second = await drawn(tester, other, room);
        KeptMeasures.clear();
        expect(second, await drawn(tester, other, room));
        expect(second, isNot(first));
      });
    }
  });

  group('an answer is kept', () {
    late int measured;
    setUp(() {
      measured = 0;
      KeptMeasures.onMeasure = (_) => measured++;
    });

    test('whatever the colour', () {
      _words('Mina').width;
      _words('Mina', style: _style.copyWith(color: Colors.red)).width;
      expect(measured, 1);
    });

    test('apart for everything that moves a letter', () {
      final all = [
        _words('Mina'),
        _words('Nina'),
        _words('Mina', style: _style.copyWith(fontSize: 21)),
        _words('Mina', style: _style.copyWith(fontWeight: FontWeight.w900)),
        _words('Mina', style: _style.copyWith(letterSpacing: 1)),
        _words('Mina', style: _style.copyWith(height: 2)),
        _words('Mina', style: _style.copyWith(fontFamily: 'Lilita One')),
        _words('Mina', scale: 1.3),
        _words('Mina', direction: TextDirection.rtl),
        _words('Mina', align: TextAlign.center),
        _words('Mina', maxLines: 1),
      ];
      for (final words in all) {
        words.sizeIn(300);
        words.sizeIn(200);
      }
      expect(measured, 2 * all.length);
      expect(all.toSet(), hasLength(all.length));
    });

    test('apart for every room its lines are counted in', () {
      final words = _words('Mina and Jo were asleep');
      expect(words.linesIn(1000), 1);
      expect(words.linesIn(80), greaterThan(1));
    });

    test('until a font arrives', () async {
      _words('Mina').width;
      await PaintingBinding.instance.handleSystemMessage({
        'type': 'fontsChange',
      });
      _words('Mina').width;
      expect(measured, 2);
    });

    testWidgets('until the phone text size changes', (tester) async {
      _words('Mina').width;
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      _words('Mina').width;
      expect(measured, 2);
    });

    test('for the newest, never more than the most', () {
      for (var i = 0; i < 3 * KeptMeasures.most; i++) {
        _words('always asked').width;
        _words('player $i').width;
        expect(KeptMeasures.held, lessThanOrEqualTo(KeptMeasures.most));
      }
      expect(measured, 3 * KeptMeasures.most + 1);
    });
  });

  test('no painter outlives its question, even one that fails', () {
    final alive = <Object>{};
    void listen(ObjectEvent event) {
      if (event.object is! TextPainter) return;
      event is ObjectCreated
          ? alive.add(event.object)
          : alive.remove(event.object);
    }

    FlutterMemoryAllocations.instance.addListener(listen);
    addTearDown(() => FlutterMemoryAllocations.instance.removeListener(listen));
    var asked = false;
    _words('Mina').ask(#seen, (painter) => asked = alive.contains(painter));
    expect(asked, isTrue);
    expect(
      () => _words('Mina').ask<int>(#fails, (_) => throw StateError('no')),
      throwsStateError,
    );
    expect(alive, isEmpty);
  });

  test('a banner breaks where its widest line is narrowest', () {
    double width(String line) => SetWords.line(
      line,
      type.screenTitle,
      scaler: TextScaler.noScaling,
      direction: TextDirection.ltr,
    ).width;
    for (final sentence in [
      'Mina and Jo were Werewolves and the village is asleep',
      'To AV Troublemaker Åsa iiiii WWWWWWWW 花子 died',
      'Mina שלום אבג and Maximilian woke',
    ]) {
      final words = sentence.split(' ');
      String line(int from, int to) => words.sublist(from, to).join(' ');
      double widest(List<String> lines) => lines.map(width).reduce(math.max);
      final best = [
        for (var i = 1; i < words.length - 1; i++)
          for (var j = i + 1; j < words.length; j++)
            widest([line(0, i), line(i, j), line(j, words.length)]),
      ].reduce(math.min);
      final set = BannerSlice.fit(
        forms: [sentence],
        minLines: 3,
        room: 1000,
        style: type.screenTitle,
        direction: TextDirection.ltr,
        scale: 1,
      );
      expect(set.lines, hasLength(3));
      expect(widest(set.lines), closeTo(best, 0.02), reason: sentence);
    }
  });

  test('a banner is set anew for whatever else changes', () {
    const sentence = 'Mina and Jo were Werewolves';
    (String, double) set({
      List<String> forms = const [sentence, 'Mina and Jo'],
      List<String>? given,
      int minLines = 2,
      double room = 330,
      double scale = 1.6,
    }) {
      final fit = BannerSlice.fit(
        forms: forms,
        given: given,
        minLines: minLines,
        room: room,
        style: type.screenTitle,
        direction: TextDirection.ltr,
        scale: scale,
      );
      return (fit.lines.join('/'), fit.factor);
    }

    for (final (what, other) in [
      ('least lines', () => set(minLines: 3)),
      ('room', () => set(room: 200)),
      ('text size', () => set(scale: 1)),
      ('forms', () => set(forms: [sentence], given: ['Mina and Jo'])),
    ]) {
      KeptMeasures.clear();
      final first = set();
      final second = other();
      KeptMeasures.clear();
      expect(second, other(), reason: what);
      expect(second, isNot(first), reason: what);
    }
  });
}
