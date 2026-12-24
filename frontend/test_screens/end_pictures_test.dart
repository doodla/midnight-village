// The end board in pictures, for a look beside its mocks: every outcome on a
// 360 x 780 phone (the mocks' size) at 2x, then a short phone and the larger
// text sizes. Run it with `just end-pictures`; it is not part of `just flutter-test`.
// `just contact-sheet <folder>` makes one sheet.
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/features/game/domain/end_story.dart';

import '../test/helpers/outcome_samples.dart';
import 'end_board_pages.dart';
import 'end_night_pages.dart';
import 'end_reveal_pages.dart';

/// Where the pictures go: `--dart-define=END_PICTURES_DIR=/some/folder`.
const _dir = String.fromEnvironment(
  'END_PICTURES_DIR',
  defaultValue: 'build/end_pictures',
);
const _ratio = 2.0;
const _phone = Size(360, 780);
const _short = Size(360, 640);

Future<void> _save(WidgetTester tester, String name) async {
  await tester.runAsync(
    () => Future.wait([
      for (final e in find.byType(Image).evaluate())
        precacheImage((e.widget as Image).image, e),
    ]),
  );
  await tester.pump();
  // The test binding turns blurred shadows into solid blocks as it paints;
  // the pictures show the real ones.
  debugDisableShadows = false;
  final png = await tester.runAsync(() async {
    final image = await captureImage(tester.binding.rootElement!);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return bytes!.buffer.asUint8List();
  });
  debugDisableShadows = true;
  Directory(_dir).createSync(recursive: true);
  File('$_dir/$name.png').writeAsBytesSync(Uint8List.fromList(png!));
}

void main() {
  final pages = <(String, Map<String, dynamic> Function(), int, bool)>[
    ('1a', () => recordedResults('results_moved_dead_card'), 0, true),
    ('1b', () => recordedResults('results_nobody_dies'), 0, true),
    ('1c', () => recordedResults('results_three_players'), 1, true),
    ('1f', () => recordedResults('results'), 0, true),
    ('1g', () => recordedResults('results_tanner_alone'), 0, true),
    ('1h', () => recordedResults('results_five'), endGuestSeat, false),
    ('tie', () => recordedResults('results_tie'), 0, true),
    ('doppel', () => recordedResults('results_doppelganger'), 1, true),
  ];
  for (final (name, results, viewer, host) in pages) {
    testWidgets(name, (tester) async {
      tester.view.devicePixelRatio = _ratio;
      addTearDown(tester.view.reset);
      await pumpEndBoard(
        tester,
        results(),
        viewer: viewer,
        host: host,
        screen: _phone,
      );
      await _save(tester, name);
    });
  }
  for (final (name, top) in [('1d', true), ('1e', false)]) {
    testWidgets(name, (tester) async {
      tester.view.devicePixelRatio = _ratio;
      addTearDown(tester.view.reset);
      await pumpEndBoard(tester, endTen(), screen: _phone, top: top);
      await _save(tester, name);
    });
  }
  for (final (name, sample, size, scale) in [
    ('short-1a', 'results_moved_dead_card', _short, 1.0),
    ('short-1f', 'results', _short, 1.0),
    ('text13-1a', 'results_moved_dead_card', _phone, 1.3),
    ('text13-1f', 'results', _phone, 1.3),
    ('text16-1a', 'results_moved_dead_card', _phone, 1.6),
    ('text16-1f', 'results', _phone, 1.6),
  ]) {
    testWidgets(name, (tester) async {
      tester.view.devicePixelRatio = _ratio;
      addTearDown(tester.view.reset);
      await pumpEndBoard(
        tester,
        recordedResults(sample),
        screen: size,
        textScale: scale,
      );
      await _save(tester, name);
    });
  }
  // What the night did to your own card (spec 3a): every hard case.
  const moved = 'results_ten_moved', still = 'results_ten_none_moved';
  for (final (name, sample, viewer, size, scale) in [
    ('own-01-one-move', 'results_moved_dead_card', 1, _phone, 1.0),
    ('own-02-away-and-back-five', 'results_five', 0, _phone, 1.0),
    ('own-03-swapped-two-others', 'results_five', 3, _phone, 1.0),
    ('own-04-movers-in-the-middle', 'results_three_players', 1, _phone, 1.0),
    (
      'own-05-robber-passed-nobody-hanged',
      'results_nobody_dies',
      1,
      _phone,
      1.0,
    ),
    ('own-06-copied-the-drunk', 'results_doppelganger_drunk', 0, _phone, 1.0),
    ('own-07-two-moves-six', 'results', 1, _phone, 1.0),
    ('own-08-ten-three-moves', moved, 1, _phone, 1.0),
    ('own-09-ten-doer-third', moved, 3, _phone, 1.0),
    ('own-10-ten-stayed', still, 1, _phone, 1.0),
    ('own-11-short-ten-three-moves', moved, 1, _short, 1.0),
    ('own-12-short-away-and-back-five', 'results_five', 0, _short, 1.0),
    ('own-13-text16-ten-three-moves', moved, 1, _phone, 1.6),
    ('own-14-text16-away-and-back-five', 'results_five', 0, _phone, 1.6),
    ('own-15-text16-stayed-five', 'results_five', 3, _phone, 1.6),
    ('own-16-short-text16-ten-three-moves', moved, 1, _short, 1.6),
    ('own-17-short-text16-ten-doer-third', moved, 3, _short, 1.6),
    ('own-18-short-text16-stayed-ten', still, 1, _short, 1.6),
  ]) {
    testWidgets(name, (tester) async {
      tester.view.devicePixelRatio = _ratio;
      addTearDown(tester.view.reset);
      await pumpEndBoard(
        tester,
        recordedResults(sample),
        viewer: viewer,
        screen: size,
        textScale: scale,
      );
      await _save(tester, name);
    });
  }
  // While the cards turn, none of it shows yet (spec 8).
  for (final (name, moment) in [
    ('own-19-reveal-hanged-up', 'big'),
    ('own-20-reveal-rows-turning', 'turning'),
  ]) {
    testWidgets(name, (tester) async {
      tester.view.devicePixelRatio = _ratio;
      addTearDown(tester.view.reset);
      await pumpEndReveal(
        tester,
        recordedResults('results_five'),
        revealMoments[moment]!,
        screen: _phone,
      );
      await _save(tester, name);
    });
  }
  // At night a board that scrolls shows down into the line's room (spec 3a).
  for (final (name, screen) in [
    ('own-23-night-short', _short),
    ('own-24-night-ten', _phone),
  ]) {
    testWidgets(name, (tester) async {
      tester.view
        ..devicePixelRatio = _ratio
        ..physicalSize = screen * _ratio;
      addTearDown(tester.view.reset);
      final results = recordedResults(screen == _short ? 'results' : moved);
      await pumpEndNight(tester, results, step: 4);
      await _save(tester, name);
    });
  }
  // What happened, at each step of a role that moved no card.
  for (final (name, sample) in [
    ('own-21-night-passed', 'results_nobody_dies'),
    ('own-22-night-in-the-middle', 'results_three_players'),
  ]) {
    testWidgets(name, (tester) async {
      tester.view
        ..devicePixelRatio = _ratio
        ..physicalSize = _phone * _ratio;
      addTearDown(tester.view.reset);
      final results = recordedResults(sample);
      await pumpEndNight(tester, results);
      final steps = nightOf(tester).story!.steps;
      final still = [
        for (final s in steps)
          if (s.kind == StoryKind.still) s.number,
      ];
      expect(still, isNotEmpty);
      for (final step in still) {
        await tester.pumpWidget(const SizedBox());
        await pumpEndNight(tester, results, step: step);
        await _save(tester, '$name-$step');
      }
    });
  }
}
