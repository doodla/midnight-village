import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/feel/phase_change.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/primitives/art_picture.dart';
import 'package:midnight_village/design_system/primitives/hanging_lantern.dart';
import 'package:midnight_village/design_system/primitives/sky_stage.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/presentation/end/end_board_view.dart';
import 'package:midnight_village/features/game/presentation/shell/table_changes.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_screen.dart';
import 'package:midnight_village/features/game/presentation/shell/vote_screen.dart';
import 'package:midnight_village/features/game/presentation/shell/waits.dart';
import 'package:midnight_village/features/settings/presentation/settings_opener.dart';

import '../../../helpers/frame_pixels.dart';
import '../../../helpers/outcome_samples.dart';
import '../../../helpers/shell_setup.dart';

// The vote opening (08 to 09) and ending (09 to the end board) through the
// real shell, each a scene over its own stage ([Motion.voteOpens],
// [Motion.voteEnds]): something moves in every frame, the arriving screen
// is all that is left at the end, a touch finishes it, reduce motion is a
// cut, late data lands on the arriving screen's own waiting frame and stands
// up there, and a phase change in the middle ends it.

const _ms = Duration(milliseconds: 1);

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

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

/// How opaque [element]'s picture is on screen: its fades and opacities
/// multiplied.
double _opacityOf(Element element) {
  var opacity = 1.0;
  if (element.widget case final Image image when image.opacity != null) {
    opacity *= image.opacity!.value;
  }
  element.visitAncestorElements((parent) {
    switch (parent.widget) {
      case final Opacity o:
        opacity *= o.opacity;
      case final FadeTransition f:
        opacity *= f.opacity.value;
    }
    return true;
  });
  return opacity;
}

/// Pumps until [screen] is in the tree and the frame that starts its
/// change has been drawn.
Future<void> _begun(WidgetTester tester, Finder screen) async {
  for (var i = 0; i < 40 && screen.evaluate().isEmpty; i++) {
    await tester.pump(_ms * 5);
  }
  expect(screen, findsOneWidget);
  await tester.pump();
}

Future<ShellSetup> _atTalk(WidgetTester tester, {bool still = false}) async {
  _phone(tester);
  final s = await ShellSetup.pump(
    tester,
    recordedMe('me_talk_ready'),
    learned: Cue.values.toSet(),
    disableAnimations: still,
    before: (s) => s.answerNightResultsSeen(),
  );
  await s.settle(tester);
  expect(find.byType(TalkScreen), findsOneWidget);
  return s;
}

Future<(ShellSetup, Map<String, dynamic>)> _atVote(
  WidgetTester tester, {
  bool still = false,
}) async {
  _phone(tester);
  final results = recordedResults('results_doppelganger');
  final s = await ShellSetup.pump(
    tester,
    recordedMe('me_voting_locked'),
    learned: Cue.values.toSet(),
    disableAnimations: still,
    before: (s) => s.answerResults(results),
  );
  await s.settle(tester);
  expect(find.byType(VoteScreen), findsOneWidget);
  return (s, results);
}

void _openVote(ShellSetup s) {
  s.answerMe(recordedMe('me_voting_unpicked'));
  s.resume();
}

void _endVote(ShellSetup s, Map<String, dynamic> results) {
  s.answerMe(resultsMeFor(results, viewer: 'Ben', host: 'Ana'));
  s.resume();
}

/// The scene begun now, walked to its end a frame of [step] at a time:
/// every frame drawn differs from the one before it.
Future<void> _movesEveryFrame(WidgetTester tester, Duration length) async {
  const step = Duration(milliseconds: 99);
  await _loadPictures(tester);
  var before = (await FramePixels.of(tester)).all.toList();
  for (var at = step; at < length; at += step) {
    await tester.pump(step);
    await _loadPictures(tester);
    final now = (await FramePixels.of(tester)).all.toList();
    var changed = 0;
    for (var i = 0; i < now.length; i++) {
      if (now[i] != before[i]) changed++;
    }
    expect(changed, greaterThan(0), reason: 'a still frame at $at');
    before = now;
  }
}

/// The held data released: [screen] stands up over [wait] from the frame it
/// comes (`TableChanges.boardLands`), moving in every frame, and is all
/// that is left once it is up.
Future<void> _lands(WidgetTester tester, Finder screen, Finder wait) async {
  await _begun(tester, screen);
  expect(wait, findsOneWidget, reason: 'the waiting frame, under it');
  final length = TableChanges.boardLands.length;
  await _movesEveryFrame(tester, length);
  await tester.pump(length);
  await tester.pump();
  expect(wait, findsNothing);
  expect(screen, findsOneWidget);
}

void main() {
  group('the vote opens', () {
    testWidgets('runs for Motion.voteOpens over its own stage and leaves '
        'only the vote', (tester) async {
      final s = await _atTalk(tester);
      _openVote(s);
      await _begun(tester, find.byType(VoteScreen));
      expect(find.byType(SkyStage), findsOneWidget);
      expect(find.byType(TalkScreen), findsOneWidget, reason: 'leaving');
      await tester.pump(Motion.voteOpens + _ms * 20);
      await tester.pump();
      expect(find.byType(SkyStage), findsNothing);
      expect(find.byType(TalkScreen), findsNothing);
      expect(find.byType(VoteScreen), findsOneWidget);
      await s.close(tester);
    });

    testWidgets('something moves in every frame', (tester) async {
      final s = await _atTalk(tester);
      _openVote(s);
      await _begun(tester, find.byType(VoteScreen));
      await _movesEveryFrame(tester, Motion.voteOpens);
      await s.close(tester);
    });

    testWidgets('a touch finishes it', (tester) async {
      final s = await _atTalk(tester);
      _openVote(s);
      await _begun(tester, find.byType(VoteScreen));
      await tester.pump(Motion.voteOpens ~/ 4);
      final finger = await tester.startGesture(const Offset(195, 60));
      await tester.pump();
      await tester.pump();
      await finger.up();
      await tester.pump();
      expect(find.byType(SkyStage), findsNothing);
      expect(find.byType(TalkScreen), findsNothing);
      await s.close(tester);
    });

    testWidgets('reduce motion: a cut', (tester) async {
      final s = await _atTalk(tester, still: true);
      _openVote(s);
      await _begun(tester, find.byType(VoteScreen));
      expect(find.byType(SkyStage), findsNothing);
      expect(find.byType(TalkScreen), findsNothing);
      await s.close(tester);
    });

    testWidgets('the vote\'s /me/ late: the scene lands on its waiting '
        'frame, and the vote stands up on it', (tester) async {
      final s = await _atTalk(tester);
      final held = s.http.hold(
        method: 'GET',
        path: '/onuw/games/${s.gameId}/me/',
      );
      _openVote(s);
      await _begun(tester, find.byType(VoteWait));
      expect(find.byType(SkyStage), findsOneWidget);
      await tester.pump(Motion.voteOpens + _ms * 20);
      await tester.pump();
      expect(find.byType(SkyStage), findsNothing);
      expect(find.byType(VoteWait), findsOneWidget);
      held.releaseAll();
      await _lands(tester, find.byType(VoteScreen), find.byType(VoteWait));
      expect(find.byType(SkyStage), findsNothing);
      await s.close(tester);
    });

    testWidgets('the vote ending in the middle of it ends it', (tester) async {
      final s = await _atTalk(tester);
      final results = recordedResults('results_doppelganger');
      s.answerResults(results);
      _openVote(s);
      await _begun(tester, find.byType(VoteScreen));
      await tester.pump(Motion.voteOpens ~/ 3);
      _endVote(s, results);
      for (
        var i = 0;
        i < 200 && find.byType(VoteScreen).evaluate().isNotEmpty;
        i++
      ) {
        await tester.pump(_ms * 20);
      }
      expect(find.byType(TalkScreen), findsNothing);
      await tester.pump(Motion.voteEnds + _ms * 20);
      await s.settle(tester);
      expect(find.byType(SkyStage), findsNothing);
      expect(find.byType(EndBoardView), findsOneWidget);
      await s.close(tester);
    });
  });

  group('the vote ends', () {
    testWidgets('runs for Motion.voteEnds over its own stage and leaves '
        'only the end board', (tester) async {
      final (s, results) = await _atVote(tester);
      _endVote(s, results);
      await _begun(tester, find.byType(EndBoardView));
      expect(find.byType(SkyStage), findsOneWidget);
      expect(find.byType(VoteScreen), findsOneWidget, reason: 'leaving');
      await tester.pump(Motion.voteEnds + _ms * 20);
      await tester.pump();
      expect(find.byType(SkyStage), findsNothing);
      expect(find.byType(VoteScreen), findsNothing);
      expect(find.byType(EndBoardView), findsOneWidget);
      await s.close(tester);
    });

    testWidgets('its first frame is the vote as it was, pixel for pixel', (
      tester,
    ) async {
      final (s, results) = await _atVote(tester);
      await _loadPictures(tester);
      final before = (await FramePixels.of(tester)).all.toList();
      _endVote(s, results);
      await _begun(tester, find.byType(EndBoardView));
      expect(find.byType(SkyStage), findsOneWidget);
      expect((await FramePixels.of(tester)).all.toList(), before);
      await s.close(tester);
    });

    testWidgets('something moves in every frame', (tester) async {
      final (s, results) = await _atVote(tester);
      _endVote(s, results);
      await _begun(tester, find.byType(EndBoardView));
      await _movesEveryFrame(tester, Motion.voteEnds);
      await s.close(tester);
    });

    testWidgets('the village lands on the skyline with no jump: the band '
        'draws what the scene drew, and only the gallows fade in', (
      tester,
    ) async {
      final (s, results) = await _atVote(tester);
      _endVote(s, results);
      await _begun(tester, find.byType(EndBoardView));
      const village = {
        'roofs': Size(627, 533),
        'hills': Size(771, 208),
        'birds': Size(921, 184),
      };
      const gallows = Size(284, 248);
      List<(Rect, double)> seen(Size picture) => [
        for (final element in find.byType(Image).evaluate())
          if (element.renderObject case final RenderBox box)
            if (((box.size.width / box.size.height) -
                        picture.width / picture.height)
                    .abs() <
                0.002)
              (
                MatrixUtils.transformRect(
                  box.getTransformTo(null),
                  Offset.zero & box.size,
                ),
                _opacityOf(element),
              ),
      ];
      var homeAt = -1;
      Rect? stood;
      var risen = 0.0;
      var between = 0;
      for (var at = 0; at <= Motion.voteEnds.inMilliseconds; at += 10) {
        final shown = {
          for (final e in village.entries)
            e.key: [
              for (final (rect, opacity) in seen(e.value))
                if (opacity > 0) rect,
            ],
        };
        final roofs = shown['roofs']!;
        if (homeAt < 0 && roofs.length > 1) {
          homeAt = at;
          for (final rects in shown.values) {
            for (final r in rects.skip(1)) {
              expect(
                r.left,
                closeTo(rects.first.left, 0.5),
                reason: 'a left off the first at $at ms',
              );
              expect(
                r.top,
                closeTo(rects.first.top, 0.5),
                reason: 'a top off the first at $at ms',
              );
              expect(
                r.width,
                closeTo(rects.first.width, 0.5),
                reason: 'a width off the first at $at ms',
              );
              expect(
                r.height,
                closeTo(rects.first.height, 0.5),
                reason: 'a height off the first at $at ms',
              );
            }
          }
        }
        for (final (rect, opacity) in seen(gallows)) {
          stood ??= rect;
          expect(rect, stood, reason: 'the gallows moved at $at ms');
          if (at < Motion.duskHome.end * Motion.voteEnds.inMilliseconds) {
            expect(opacity, 0, reason: 'gallows before home at $at ms');
          }
          expect(opacity, greaterThanOrEqualTo(risen));
          if (opacity > 0 && opacity < 1) between++;
          risen = opacity;
        }
        await tester.pump(const Duration(milliseconds: 10));
      }
      final home = Motion.duskHome.end * Motion.voteEnds.inMilliseconds;
      expect(
        homeAt,
        greaterThan(home - 100),
        reason: 'the band took over at $homeAt ms, before home',
      );
      expect(
        homeAt,
        lessThan(home + 100),
        reason: 'the band took over at $homeAt ms, after home',
      );
      expect(
        between,
        greaterThan(5),
        reason: 'the gallows faded in over several frames, not all at once',
      );
      expect(risen, 1, reason: 'the gallows have all come by the end');
      expect(stood, isNotNull);
      await tester.pump(Motion.voteEnds);
      await s.close(tester);
    });

    testWidgets('the board stood up in it: its reveal goes on from the '
        'scene, its held beat skipped', (tester) async {
      final (s, results) = await _atVote(tester);
      _endVote(s, results);
      await _begun(tester, find.byType(EndBoardView));
      await tester.pump(Motion.voteEnds - _ms * 99);
      await _movesEveryFrame(tester, Motion.settle + _ms * 99);
      await s.close(tester);
    });

    testWidgets('a touch finishes it', (tester) async {
      final (s, results) = await _atVote(tester);
      _endVote(s, results);
      await _begun(tester, find.byType(EndBoardView));
      await tester.pump(Motion.voteEnds ~/ 4);
      final finger = await tester.startGesture(const Offset(195, 60));
      await tester.pump();
      await tester.pump();
      await finger.up();
      await tester.pump();
      expect(find.byType(SkyStage), findsNothing);
      expect(find.byType(VoteScreen), findsNothing);
      await s.close(tester);
    });

    testWidgets('reduce motion: a cut', (tester) async {
      final (s, results) = await _atVote(tester, still: true);
      _endVote(s, results);
      await _begun(tester, find.byType(EndBoardView));
      expect(find.byType(SkyStage), findsNothing);
      expect(find.byType(VoteScreen), findsNothing);
      await s.close(tester);
    });

    for (final size in const [Size(360, 640), Size(390, 844), Size(412, 915)]) {
      testWidgets('the results late at ${size.width.toInt()}: only dark ground '
          'under the village as it goes, no day sky and no sun', (
        tester,
      ) async {
        final (s, results) = await _atVote(tester);
        tester.view.physicalSize = size;
        await tester.pump();
        await _loadPictures(tester);
        final held = s.http.hold(
          method: 'GET',
          path: '/onuw/games/${s.gameId}/results/',
        );
        _endVote(s, results);
        await _begun(tester, find.byType(EndWaiting));
        const roofs = Size(627, 533);
        var looked = 0, suns = 0;
        for (var at = 0; at < Motion.voteEnds.inMilliseconds; at += 16) {
          final foot = [
            for (final e in find.byType(Image).evaluate())
              if (e.renderObject case final RenderBox box)
                if ((box.size.aspectRatio - roofs.aspectRatio).abs() < 0.002)
                  MatrixUtils.transformRect(
                    box.getTransformTo(null),
                    Offset.zero & box.size,
                  ).bottom,
          ].fold(0.0, math.max);
          expect(foot, greaterThan(0), reason: 'the roofs at $at ms');
          for (final e in find.byType(ArtPicture).evaluate()) {
            if (!(e.widget as ArtPicture).image.path.contains('/sun')) continue;
            final box = e.renderObject! as RenderBox;
            final sun = MatrixUtils.transformRect(
              box.getTransformTo(null),
              Offset.zero & box.size,
            );
            suns++;
            if (foot >= size.height) continue;
            expect(
              sun.bottom,
              lessThanOrEqualTo(foot),
              reason: 'the sun under the village at $at ms',
            );
          }
          expect(
            tester
                .widgetList<HangingLantern>(find.byType(HangingLantern))
                .where((l) => l.down),
            isEmpty,
            reason: 'a lantern let down for a result that may come at once',
          );
          // The vote's last paper slip has folded by then.
          if (at >= 440 && foot < size.height - 4) {
            final frame = await FramePixels.of(tester);
            // The settings' cog stands on the ground: its own square is iron.
            final cog = tester.getRect(find.byType(SettingsOpener));
            for (var y = foot + 3; y < size.height; y += 8) {
              for (var x = 4.0; x < size.width; x += 8) {
                if (cog.contains(Offset(x, y))) continue;
                looked++;
                final color = Color(frame.at(x, y));
                expect(
                  color.computeLuminance(),
                  lessThan(0.2),
                  reason: '$color at ($x, $y) after $at ms, foot at $foot',
                );
              }
            }
          }
          await tester.pump(_ms * 16);
        }
        expect(looked, greaterThan(1000));
        expect(suns, greaterThan(5));
        held.releaseAll();
        await _lands(
          tester,
          find.byType(EndBoardView),
          find.byType(EndWaiting),
        );
        await s.close(tester);
      });
    }

    for (final late in const [560, 600, 640]) {
      test('the results $late ms late: the board still stands up in even '
          'steps, and is up as the change ends', () {
        const length = Motion.voteEnds;
        final run = TableChanges.voteEnds
            .runs(const [ScreenPart.board], leaving: false)
            .single!
            .from(late / length.inMilliseconds);
        expect(run.at(1), 1);
        final step = 16 / length.inMilliseconds;
        for (var at = run.start; at < 1; at += step) {
          expect(run.at(at + step) - run.at(at), lessThan(0.09));
        }
        expect(run.at(1 - step), greaterThan(0.9));
      });
    }

    for (final late in const [660, 740, 820]) {
      testWidgets('the results $late ms late, as the change ends: no lantern '
          'is let down for them any more', (tester) async {
        final (s, results) = await _atVote(tester);
        final held = s.http.hold(
          method: 'GET',
          path: '/onuw/games/${s.gameId}/results/',
        );
        _endVote(s, results);
        await _begun(tester, find.byType(EndWaiting));
        await tester.pump(_ms * late);
        held.releaseAll();
        for (var at = 0; at < 1000; at += 16) {
          await tester.pump(_ms * 16);
          expect(
            tester
                .widgetList<HangingLantern>(find.byType(HangingLantern))
                .where((l) => l.down),
            isEmpty,
            reason: '$at ms after they came',
          );
        }
        expect(find.byType(EndBoardView), findsOneWidget);
        await s.close(tester);
      });
    }

    testWidgets('the results very late: the lantern comes once the change is '
        'over', (tester) async {
      final (s, results) = await _atVote(tester);
      final held = s.http.hold(
        method: 'GET',
        path: '/onuw/games/${s.gameId}/results/',
      );
      _endVote(s, results);
      await _begun(tester, find.byType(EndWaiting));
      await tester.pump(Motion.voteEnds + _ms * 20);
      await tester.pump();
      expect(
        tester.widget<HangingLantern>(find.byType(HangingLantern)).down,
        isTrue,
      );
      held.releaseAll();
      await _lands(tester, find.byType(EndBoardView), find.byType(EndWaiting));
      await s.close(tester);
    });

    testWidgets('the results late: the scene lands on the end board\'s '
        'waiting frame, and the board stands up on it', (tester) async {
      final (s, results) = await _atVote(tester);
      final held = s.http.hold(
        method: 'GET',
        path: '/onuw/games/${s.gameId}/results/',
      );
      _endVote(s, results);
      await _begun(tester, find.byType(EndWaiting));
      expect(find.byType(SkyStage), findsOneWidget);
      await tester.pump(Motion.voteEnds + _ms * 20);
      await tester.pump();
      expect(find.byType(SkyStage), findsNothing);
      expect(find.byType(EndWaiting), findsOneWidget);
      held.releaseAll();
      await _lands(tester, find.byType(EndBoardView), find.byType(EndWaiting));
      expect(find.byType(SkyStage), findsNothing);
      await s.close(tester);
    });
  });
}
