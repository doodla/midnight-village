// The nightfall, the dawn, the vote opening and the vote ending in motion: each scene change of the table's shell
// pumped to fixed times, a PNG per frame and one strip of them side by side.
// Run it with `just scene-frames` (see frontend/CLAUDE.md); it is not part of
// `just flutter-test`. The same run on a shell that crossfades gives the "before".
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/primitives/sky_stage.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/presentation/shell/night_screen.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_screen.dart';
import 'package:midnight_village/features/game/presentation/shell/waits.dart';
import 'package:midnight_village/features/game/presentation/shell/end_screen.dart';
import 'package:midnight_village/features/game/presentation/shell/vote_screen.dart';
import 'package:midnight_village/features/game/presentation/shell/your_card_screen.dart';
import 'package:midnight_village/features/lobby/presentation/at_table_screen.dart';

import '../test/helpers/contract/server_json.dart' show serverMyTable;
import '../test/helpers/finger.dart';
import '../test/helpers/mock_http_client.dart';
import '../test/helpers/outcome_samples.dart';
import '../test/helpers/shell_setup.dart';

/// Where the frames go: `--dart-define=SCENE_FRAMES_DIR=/some/folder`.
const _dir = String.fromEnvironment(
  'SCENE_FRAMES_DIR',
  defaultValue: 'build/scene_frames',
);

/// What to call the run: `after` (the scenes) or `before` (a crossfade).
const _label = String.fromEnvironment(
  'SCENE_FRAMES_LABEL',
  defaultValue: 'run',
);

/// How many frames of the change, evenly from the first to the last; or, with
/// `--dart-define=SCENE_FRAMES_STEP_MS=17`, one every that many milliseconds
/// (for an animation at real speed; no strip is made then).
const _frames = 8;
const _stepMs = int.fromEnvironment('SCENE_FRAMES_STEP_MS');

const _width = 390.0;
const _height = 844.0;
const _ratio = 2.0;

Future<void> _phone(WidgetTester tester) async {
  tester.view.physicalSize = const Size(_width * _ratio, _height * _ratio);
  tester.view.devicePixelRatio = _ratio;
  addTearDown(tester.view.reset);
  WidgetsApp.debugAllowBannerOverride = false;
  addTearDown(() => WidgetsApp.debugAllowBannerOverride = true);
}

/// Image providers load on real I/O, which the test clock never waits for:
/// load every picture on screen for real, then draw again.
Future<void> _loadPictures(WidgetTester tester) async {
  final images = [
    for (final element in find.byType(Image).evaluate())
      ((element.widget as Image).image, element),
  ];
  if (images.isEmpty) return;
  await tester.runAsync(
    () => Future.wait([
      for (final (provider, context) in images)
        precacheImage(provider, context),
    ]),
  );
  await tester.pump();
}

Future<Uint8List> _png(WidgetTester tester) async {
  final png = await tester.runAsync(() async {
    final image = await captureImage(tester.binding.rootElement!);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return bytes!.buffer.asUint8List();
  });
  return png!;
}

/// With a [trigger], first films [_lead] of the screen before it at the
/// step, then pulls it. Pumps until [arrived] is on screen (the change has
/// begun), loads what the scene draws, then captures [_frames] frames evenly
/// from the start to [over] later, and writes them and a strip.
Future<void> _film(
  WidgetTester tester,
  String name, {
  required Finder arrived,
  required Duration over,
  int frames = _frames,
  (Duration, void Function())? midway,
  void Function()? trigger,
}) async {
  var lead = 0;
  if (trigger != null && _stepMs > 0) {
    final out = Directory('$_dir/$name')..createSync(recursive: true);
    for (var ms = -_lead.inMilliseconds; ms < 0; ms += _stepMs) {
      await tester.pump(const Duration(milliseconds: _stepMs));
      File(
        '${out.path}/$_label-${(lead++).toString().padLeft(3, '0')}'
        '-${ms}ms.png',
      ).writeAsBytesSync(await _png(tester));
    }
  }
  trigger?.call();
  for (var i = 0; i < 40 && arrived.evaluate().isEmpty; i++) {
    await tester.pump(const Duration(milliseconds: 5));
  }
  expect(arrived, findsWidgets);
  // The scene's first frame: its art is requested now, loaded, and drawn.
  await tester.pump();
  await _loadPictures(tester);
  final out = Directory('$_dir/$name')..createSync(recursive: true);
  final shots = <img.Image>[];
  var at = Duration.zero;
  final count = _stepMs > 0 ? over.inMilliseconds ~/ _stepMs + 1 : frames;
  for (var i = 0; i < count; i++) {
    final when = _stepMs > 0
        ? Duration(milliseconds: i * _stepMs)
        : over * i ~/ (frames - 1);
    if (midway case (final from, final act)? when from > at && from <= when) {
      await tester.pump(from - at);
      act();
      at = from;
    }
    await tester.pump(when - at);
    at = when;
    await _loadPictures(tester);
    final png = await _png(tester);
    File(
      '${out.path}/$_label-${(lead + i).toString().padLeft(3, '0')}'
      '-${when.inMilliseconds}ms.png',
    ).writeAsBytesSync(png);
    shots.add(img.decodePng(png)!);
  }
  if (_stepMs == 0) _writeStrip(shots, '$_dir/$name/$_label-strip.png');
  // Let the rest of the change finish before the test ends.
  await tester.pump(const Duration(seconds: 1));
}

void _writeStrip(List<img.Image> frames, String to) {
  const gap = 12;
  final small = [
    for (final frame in frames) img.copyResize(frame, width: frame.width ~/ 2),
  ];
  final strip = img.Image(
    width: small.length * (small.first.width + gap) - gap,
    height: small.first.height,
  )..clear(img.ColorRgb8(128, 128, 128));
  for (var i = 0; i < small.length; i++) {
    img.compositeImage(strip, small[i], dstX: i * (small.first.width + gap));
  }
  File(to).writeAsBytesSync(img.encodePng(strip));
}

void main() {
  for (final (name, open, rest) in [
    ('again', false, 14),
    ('again-story', true, 14),
    ('again-reveal', false, 0),
  ]) {
    testWidgets('$name: the end board back to the table', (tester) async {
      await _phone(tester);
      final results = recordedResults('results');
      late final ShellSetup s;
      if (rest > 0) {
        s = await ShellSetup.pump(
          tester,
          resultsMeFor(results, viewer: 'Ana', host: 'Ana'),
          learned: Cue.values.toSet(),
          before: (s) => s.answerResults(results),
        );
        await s.settle(tester);
      } else {
        s = await ShellSetup.pump(
          tester,
          recordedMe('me_voting_locked'),
          learned: Cue.values.toSet(),
          before: (s) => s.answerResults(results),
        );
        await s.settle(tester);
        await _loadPictures(tester);
        s.answerMe(resultsMeFor(results, viewer: 'Ana', host: 'Ana'));
        s.resume();
        for (var i = 0; i < 36; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
      }
      await _loadPictures(tester);
      await tester.pump(Duration(seconds: rest));
      await _loadPictures(tester);
      if (open) {
        await pressLikeAFinger(
          tester,
          find.bySemanticsLabel(EndCopy.whatHappened).first,
        );
        for (var i = 0; i < 20; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        await _loadPictures(tester);
      }
      final code = s.me['lobby_code'] as String;
      final again = s.playedAgain();
      s.http.answer('POST', '/lobbies/$code/play-again/', again);
      s.http.answer('GET', '/lobbies/$code/', {...again, 'code': code});
      await pressLikeAFinger(
        tester,
        find.text(EndCopy.playAgain).first,
        beforeLift: () => s.answerTable(
          serverMyTable(
            code: code,
            isHost: true,
            gameId: s.gameId,
            phase: 'results',
          ),
        ),
      );
      await _film(
        tester,
        name,
        arrived: find.byType(AtTableScreen),
        over: const Duration(milliseconds: 1200),
        frames: 13,
      );
      await s.close(tester);
    });
  }

  testWidgets('nightfall: the deal to the card', (tester) async {
    final s = await _atTable(tester);
    await _film(
      tester,
      'nightfall',
      arrived: find.byType(YourCardScreen),
      over: _nightfall + _lead,
      frames: 11,
      trigger: () {
        s.answerMe(recordedMe('me_look_stage'));
        s.resume();
      },
    );
    await s.close(tester);
  });

  testWidgets('nightfall held: the card\'s /me/ not in yet', (tester) async {
    final s = await _atTable(tester);
    final held = s.http.hold(
      method: 'GET',
      path: '/onuw/games/${s.gameId}/me/',
    );
    await _film(
      tester,
      'nightfall-held',
      arrived: find.byType(SkyStage),
      over: _nightfall * 2 + _letGo,
      frames: 5,
      midway: (_nightfall + _letGo, held.releaseAll),
      trigger: () {
        s.hearsTheDeal(tester);
        s.answerMe(recordedMe('me_look_stage'));
        s.resume();
      },
    );
    expect(find.byType(CardWait), findsNothing);
    await tester.pump(const Duration(seconds: 2));
    await s.close(tester);
  });

  testWidgets('dawn: the night to the talk', (tester) async {
    await _phone(tester);
    final s = await ShellSetup.pump(
      tester,
      recordedMe('me_choose_prompt_seer'),
      learned: const {Cue.hold},
      before: (s) => s.answerNightResultsSeen(),
    );
    await s.settle(tester);
    expect(find.byType(NightScreen), findsOneWidget);
    await _loadPictures(tester);
    await tester.pump(const Duration(seconds: 1));
    s.answerMe(recordedMe('me_discussion_choose_seer'));
    s.resume();
    await _film(
      tester,
      'dawn',
      arrived: find.byType(TalkScreen),
      over: _dawn,
      frames: 11,
    );
    await s.close(tester);
  });

  testWidgets('dawn held: the talk\'s /me/ not in yet', (tester) async {
    await _phone(tester);
    final s = await ShellSetup.pump(
      tester,
      recordedMe('me_choose_prompt_seer'),
      learned: const {Cue.hold},
      before: (s) => s.answerNightResultsSeen(),
    );
    await s.settle(tester);
    await _loadPictures(tester);
    await tester.pump(const Duration(seconds: 1));
    final held = s.http.hold(
      method: 'GET',
      path: '/onuw/games/${s.gameId}/me/',
    );
    s.answerMe(recordedMe('me_discussion_choose_seer'));
    s.resume();
    await _film(
      tester,
      'dawn-held',
      arrived: find.byType(SkyStage),
      over: _dawn * 2 + _letGo,
      frames: 5,
      midway: (_dawn + _letGo, held.releaseAll),
    );
    await tester.pump(const Duration(seconds: 2));
    await s.close(tester);
  });

  testWidgets('vote: the talk to the vote', (tester) async {
    final s = await _atTalk(tester);
    await _film(
      tester,
      'vote',
      arrived: find.byType(VoteScreen),
      over: _voteOpens + _lead,
      frames: 11,
      trigger: () {
        s.answerMe(recordedMe('me_voting_unpicked'));
        s.resume();
      },
    );
    await s.close(tester);
  });

  testWidgets('vote held: the vote\'s /me/ not in yet', (tester) async {
    final s = await _atTalk(tester);
    final held = s.http.hold(
      method: 'GET',
      path: '/onuw/games/${s.gameId}/me/',
    );
    s.answerMe(recordedMe('me_voting_unpicked'));
    s.resume();
    await _film(
      tester,
      'vote-held',
      arrived: find.byType(SkyStage),
      over: _voteOpens * 2 + _letGo,
      frames: 5,
      midway: (_voteOpens + _letGo, held.releaseAll),
    );
    expect(find.byType(VoteWait), findsNothing);
    await tester.pump(const Duration(seconds: 2));
    await s.close(tester);
  });

  testWidgets('end: the vote to the end board', (tester) async {
    final (s, results) = await _atVote(tester);
    await _film(
      tester,
      'end',
      arrived: find.byType(EndScreen),
      over: _voteEnds + _lead,
      frames: 11,
      trigger: () {
        s.answerMe(resultsMeFor(results, viewer: 'Ben', host: 'Ana'));
        s.resume();
      },
    );
    await tester.pump(const Duration(seconds: 10));
    await s.close(tester);
  });

  testWidgets('end held: the results not in yet', (tester) async {
    final (s, results) = await _atVote(tester);
    final held = s.http.hold(
      method: 'GET',
      path: '/onuw/games/${s.gameId}/results/',
    );
    s.answerMe(resultsMeFor(results, viewer: 'Ben', host: 'Ana'));
    s.resume();
    await _film(
      tester,
      'end-held',
      arrived: find.byType(SkyStage),
      over: _voteEnds * 2 + _letGo,
      frames: 5,
      midway: (_voteEnds + _letGo, held.releaseAll),
    );
    expect(find.byType(EndWaiting), findsNothing);
    await tester.pump(const Duration(seconds: 10));
    await s.close(tester);
  });
}

/// The talk (08), its pictures loaded, before the vote opens.
Future<ShellSetup> _atTalk(WidgetTester tester) async {
  await _phone(tester);
  final s = await ShellSetup.pump(
    tester,
    recordedMe('me_talk_ready'),
    learned: Cue.values.toSet(),
    before: (s) => s.answerNightResultsSeen(),
  );
  await s.settle(tester);
  expect(find.byType(TalkScreen), findsOneWidget);
  await _loadPictures(tester);
  await tester.pump(const Duration(seconds: 1));
  return s;
}

/// The vote (09), a vote given, its pictures loaded, before it ends; and the
/// results the end board will show.
Future<(ShellSetup, Map<String, dynamic>)> _atVote(WidgetTester tester) async {
  await _phone(tester);
  final results = recordedResults('results_doppelganger');
  final s = await ShellSetup.pump(
    tester,
    recordedMe('me_voting_locked'),
    learned: Cue.values.toSet(),
    before: (s) => s.answerResults(results),
  );
  await s.settle(tester);
  expect(find.byType(VoteScreen), findsOneWidget);
  await _loadPictures(tester);
  await tester.pump(const Duration(seconds: 1));
  return (s, results);
}

/// The length of a scene ([Motion.nightfall], [Motion.dawn]); a crossfade
/// is shorter, so the "before" run films the same span and ends on the
/// finished screen.
final _nightfall = Motion.nightfall;
final _dawn = Motion.dawn;
final _voteOpens = Motion.voteOpens;
final _voteEnds = Motion.voteEnds;

/// How much of the screen before a triggered change is filmed, and after it.
const _lead = Duration(milliseconds: 300);

/// The table (02) waiting, as it does before a deal, its pictures loaded.
Future<ShellSetup> _atTable(WidgetTester tester) async {
  await _phone(tester);
  final s = await ShellSetup.pump(
    tester,
    recordedMe('me_look_stage'),
    learned: const {},
  );
  await s.settle(tester);
  final code = s.me['lobby_code'] as String;
  s.answerLobby(code);
  s.answerTable(
    serverMyTable(code: code, isHost: true, gameId: s.gameId, phase: 'results'),
  );
  s.resume();
  await s.settle(tester);
  await s.settle(tester);
  expect(find.byType(AtTableScreen), findsOneWidget);
  await _loadPictures(tester);
  await tester.pump(const Duration(seconds: 1));
  return s;
}

/// How long the held dawn rests on its picture before the talk's `/me/` comes.
const _letGo = Duration(milliseconds: 300);
