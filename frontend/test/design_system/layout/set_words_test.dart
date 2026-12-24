import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:midnight_village/design_system/layout/set_words.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/design_system/primitives/deck_pile.dart';
import 'package:midnight_village/design_system/primitives/fit_line.dart';
import 'package:midnight_village/design_system/primitives/name_tag.dart';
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
    final own = [
      for (final file in libFiles(
        allowed: const {
          'lib/design_system/layout/set_words.dart':
              'the one place that measures, and keeps the answer',
          'lib/design_system/primitives/cut_title.dart':
              'paints its letters with the painter it lays out',
          'lib/design_system/primitives/fit_line.dart':
              'tries smaller sizes inside one kept answer',
        },
      ))
        if (file.code.contains('TextPainter(')) file.path,
    ];
    expect(own, isEmpty, reason: 'measure with SetWords, which keeps it');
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
}
