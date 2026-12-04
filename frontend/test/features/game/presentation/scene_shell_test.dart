import '../../../helpers/finger.dart';
import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/primitives/sealed_note.dart';
import 'package:midnight_village/design_system/primitives/clock_banner.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/feel/part_mark.dart';
import 'package:midnight_village/design_system/feel/phase_change.dart';
import 'package:midnight_village/design_system/primitives/art_picture.dart';
import 'package:midnight_village/design_system/primitives/dawn_sky.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/night/night_board.dart';
import 'package:midnight_village/design_system/primitives/face_down_card.dart';
import 'package:midnight_village/design_system/primitives/layered_art.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/skin/art_set.dart';
import 'package:midnight_village/design_system/skin/skin_id.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/presentation/shell/end_screen.dart';
import 'package:midnight_village/features/game/presentation/shell/night_screen.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_screen.dart';
import 'package:midnight_village/features/game/presentation/shell/vote_screen.dart';
import 'package:midnight_village/features/game/presentation/shell/waits.dart';
import 'package:midnight_village/features/game/presentation/shell/your_card_screen.dart';
import 'package:midnight_village/features/lobby/presentation/at_table_screen.dart';

import '../../../helpers/act_time.dart';
import '../../../helpers/contract/server_json.dart' show serverMyTable;
import '../../../helpers/frame_pixels.dart';
import '../../../helpers/mock_http_client.dart' show HeldReplies;
import '../../../helpers/outcome_samples.dart';
import '../../../helpers/shell_setup.dart';

/// The dusk and the dawn through the real shell: the dusk is a scene
/// ([Motion.scene]), the dawn folds the night's parts away over its own
/// stage ([Motion.dawn]); every other change stays a crossfade
/// ([Motion.settle]). With reduce motion the dusk is a cut and the dawn a
/// crossfade. The moment of the change is the one the shell shows the new
/// screen in (a fetch answered).
const _ms = Duration(milliseconds: 1);

/// Pumps until [screen] is in the tree and the frame that starts its
/// change has been drawn: time zero of the change.
Future<void> _begun(WidgetTester tester, Finder screen) async {
  for (var i = 0; i < 40 && screen.evaluate().isEmpty; i++) {
    await tester.pump(const Duration(milliseconds: 5));
  }
  expect(screen, findsOneWidget);
  await tester.pump();
}

/// The paper edge of the sinking screen, while a scene runs.
Finder get _sceneArt => find.byKey(const ValueKey('scene'));

/// The arriving screen's primary button is on show by [share] of the scene:
/// on the screen.
Future<void> _buttonShownBy(
  WidgetTester tester, {
  required Finder button,
  required double share,
}) async {
  await tester.pump(Motion.scene * share);
  final rect = tester.getRect(button);
  final height = tester.view.physicalSize.height / tester.view.devicePixelRatio;
  final reason = 'the button is on show by ${share * 100} % of the scene';
  expect(rect.top, greaterThanOrEqualTo(0), reason: reason);
  expect(rect.bottom, lessThanOrEqualTo(height), reason: reason);
}

/// The parted screen [found] is drawn in, and its box in it.
(RenderPartedScreen, Rect) _screenOf(WidgetTester tester, Finder found) {
  final box = tester.renderObject<RenderBox>(found.first);
  RenderObject? at = box.parent;
  while (at != null && at is! RenderPartedScreen) {
    at = at.parent;
  }
  final screen = at! as RenderPartedScreen;
  return (
    screen,
    screen.globalToLocal(box.localToGlobal(Offset.zero)) & box.size,
  );
}

PartLook _look(WidgetTester tester, Finder found) {
  final (screen, rect) = _screenOf(tester, found);
  return screen.lookAt(rect.center);
}

/// How much of [found] is there to read and use now.
double _inkOf(WidgetTester tester, Finder found) {
  final (screen, rect) = _screenOf(tester, found);
  return screen.inkOver(rect);
}

Finder _stillSun() => find.descendant(
  of: _talkBanner(),
  matching: find.byWidgetPredicate(
    (w) =>
        w is ArtPicture &&
        w.image.path == SkinId.fallback.skin.art.dawn(DawnPiece.sun).path,
  ),
);

/// Every picture on screen loaded for real (the test clock never waits for
/// image I/O), then drawn again.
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

/// A phone's size, in whole pixels (so each frame is read quickly).
void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

/// Every frame of the change running now, [length] long, each 40 ms: no
/// pixel of the window is left unpainted (no gap opens at an edge of the
/// screen).
Future<void> _noGaps(
  WidgetTester tester, [
  Duration length = Motion.scene,
]) async {
  await _loadPictures(tester);
  for (var at = 0; at <= length.inMilliseconds + 40; at += 40) {
    await _loadPictures(tester);
    final frame = await FramePixels.of(tester);
    expect(frame.unpainted, 0, reason: 'a gap at $at ms');
    await tester.pump(const Duration(milliseconds: 40));
  }
}

Future<ShellSetup> _atNight(WidgetTester tester, {bool still = false}) async {
  final s = await ShellSetup.pump(
    tester,
    recordedMe('me_choose_prompt_seer'),
    learned: const {Cue.hold},
    disableAnimations: still,
    before: (s) => s.answerNightResultsSeen(),
  );
  await s.settle(tester);
  expect(find.byType(NightBoard), findsOneWidget);
  return s;
}

Future<ShellSetup> _atTable(WidgetTester tester, {bool still = false}) async {
  final s = await ShellSetup.pump(
    tester,
    recordedMe('me_look_stage'),
    disableAnimations: still,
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
  return s;
}

/// Whether the layer [file] of [id] has been asked for (decoding or decoded)
/// at the size a 390 x 844 phone draws it: the key the shell's warm-up and the
/// screen's own picture share.
Future<bool> _asked(
  WidgetTester tester,
  LayeredSceneId id,
  String file,
  Size box,
) async {
  final art = SkinId.fallback.skin.art;
  final scene = art.layeredScene(id);
  final layer = scene.files.firstWhere((l) => l.file == file);
  final size = SceneGeometry.cover(scene, box).rect(layer.anchor, layer.size);
  final provider = art.layer(id, layer).decodedFor(size.size, 1);
  final key = await tester.runAsync(
    () => provider.obtainKey(ImageConfiguration.empty),
  );
  return PaintingBinding.instance.imageCache.statusForKey(key!).tracked;
}

/// Every sun and moon drawn now anywhere in the window (the stage's and a
/// header's still sun; a disc's paper shadow is not one), by name, each
/// with where its box's top is against the line under which the roofs hide
/// everything (above it: less than 0).
List<(String, double)> _discs(WidgetTester tester) {
  final stage = find.byType(DawnSky);
  if (stage.evaluate().isEmpty) return [];
  final art = DawnSky.art(SkinId.fallback.skin);
  final names = {art[0].$1.path: 'moon', art[1].$1.path: 'sun'};
  final box = tester.getRect(stage);
  final scale = math.max(
    box.width / DawnSky.design.width,
    box.height / DawnSky.design.height,
  );
  final line = box.bottom - (DawnSky.design.height - DawnSky.roofLine) * scale;
  return [
    for (final element in find.byType(ArtPicture).evaluate())
      if ((element.widget as ArtPicture).tint == null)
        if (names[(element.widget as ArtPicture).image.path] case final name?)
          (
            name,
            MatrixUtils.transformRect(
                  (element.renderObject! as RenderBox).getTransformTo(null),
                  Offset.zero & (element.renderObject! as RenderBox).size,
                ).top -
                line,
          ),
  ];
}

/// How each part of the arriving talk (its wait, then itself) looks now,
/// by name and place.
Map<String, PartLook> _arriving(WidgetTester tester) {
  final talk = find.byWidgetPredicate((w) => w is TalkScreen || w is TalkWait);
  if (talk.evaluate().isEmpty) return {};
  final (screen, _) = _screenOf(tester, talk);
  final looks = <String, PartLook>{};
  void visit(RenderObject node) {
    if (node is RenderPartMark && node.hasSize) {
      final at = screen.globalToLocal(
        node.localToGlobal(node.size.center(Offset.zero)),
      );
      looks['${node.name} at ${at.dy.round()}'] = screen.lookAt(at);
    }
    node.visitChildren(visit);
  }

  screen.visitChildren(visit);
  return looks;
}

/// Walks the dawn begun now to its end, [step] a frame, the talk's `/me/`
/// let go after [release] when held: one disc at a time, each out of sight
/// behind the roofs for a 60 fps frame before it goes and after it comes,
/// and no part of the talk is there whole in a frame it was not there at all
/// in the one before; its header stands, and its button if it came by the
/// end (its waiting frame has none), after the sun has come to rest.
Future<void> _walkDawn(
  WidgetTester tester, {
  HeldReplies? held,
  Duration release = Duration.zero,
  Duration step = const Duration(milliseconds: 4),
}) async {
  const frame = Duration(milliseconds: 16);
  var before = _arriving(tester);
  var discs = {for (final (name, _) in _discs(tester)) name};
  var at = Duration.zero;
  var seen = <String>{};
  final stood = <String>{};
  final drawn = <(Duration, String, double)>[];
  final turns = <(String, Duration, Duration)>[];
  var talk = false;
  Duration? headerUp;
  bool whole(PartLook look) =>
      !look.moving && look.height >= 1 && look.alpha >= 1;
  bool absent(PartLook? look) =>
      look == null || look.height <= 0 || look.alpha <= 0;
  while (find.byType(DawnSky).evaluate().isNotEmpty) {
    if (held != null && at >= release) {
      held.releaseAll();
      held = null;
    }
    await tester.pump(step);
    at += step;
    final drawnNow = _discs(tester);
    final now = {for (final (name, _) in drawnNow) name};
    seen = {...seen, ...now};
    expect(drawnNow.length, lessThanOrEqualTo(1), reason: '$at: $drawnNow');
    if (find.byType(DawnSky).evaluate().isNotEmpty) {
      for (final (name, edge) in drawnNow) {
        drawn.add((at, name, edge));
      }
      for (final name in {...discs, ...now}) {
        if (!discs.contains(name)) turns.add((name, at, at + frame));
        if (!now.contains(name)) turns.add((name, at - frame, at));
      }
    }
    discs = now;
    final looks = _arriving(tester);
    talk |= find.byType(TalkScreen).evaluate().isNotEmpty;
    for (final MapEntry(key: part, value: look) in looks.entries) {
      if (look.moving) stood.add(part.split(' at ').first);
      if (look.moving && part.startsWith('${ScreenPart.header}')) {
        headerUp ??= at;
      }
      if (absent(before[part])) {
        expect(whole(look), isFalse, reason: '$part cuts in at $at');
      }
    }
    before = looks;
    expect(at, lessThan(Motion.dawn * 4), reason: 'the dawn ends');
  }
  expect(seen, {'moon', 'sun'}, reason: 'both discs were drawn');
  expect(turns, hasLength(2), reason: 'the moon goes, the sun comes');
  for (final (name, from, to) in turns) {
    for (final (time, disc, edge) in drawn) {
      if (disc == name && time >= from && time <= to) {
        expect(edge, greaterThanOrEqualTo(0), reason: '$name at $time');
      }
    }
  }
  final sun = [
    for (final (time, disc, edge) in drawn)
      if (disc == 'sun') (time, edge),
  ];
  final sunStill = sun.lastWhere((frame) => frame.$2 != sun.last.$2).$1;
  expect(
    sunStill,
    lessThan(headerUp!),
    reason: 'the sun is at rest before the header stands',
  );
  expect(
    stood,
    containsAll([if (talk) '${ScreenPart.foot}', '${ScreenPart.header}']),
    reason: 'the talk\'s button (once it is there) and header stood',
  );
}

void main() {
  group('the headers\' layers are decoded before their scenes', () {
    testWidgets('the shell asks for the village', (tester) async {
      _phone(tester);
      PaintingBinding.instance.imageCache.clear();
      const night = Size(390, 520);
      final s = await ShellSetup.pump(
        tester,
        recordedMe('me_look_stage'),
        learned: const {},
      );
      await s.settle(tester);
      // At the table (02) or the card (04): the village is asked for.
      expect(
        await _asked(tester, LayeredSceneId.nightVillage, 'moon', night),
        isTrue,
      );
      await s.close(tester);
    });
  });

  group('the dawn: night to talk', () {
    testWidgets('runs for Motion.dawn over its own stage, not the crossfade, '
        'and finishes on the talk with its still sun', (tester) async {
      _phone(tester);
      final s = await _atNight(tester);
      s.answerMe(recordedMe('me_discussion_choose_seer'));
      s.resume();
      await _begun(tester, find.byType(TalkScreen));
      expect(find.byType(NightBoard), findsOneWidget, reason: 'leaving');
      expect(find.byType(DawnSky), findsOneWidget, reason: 'the stage');
      expect(_sceneArt, findsNothing, reason: 'no sheet slides');
      await tester.pump(Motion.settle + _ms * 40);
      expect(
        find.byType(NightBoard),
        findsOneWidget,
        reason: 'a crossfade would be over by now',
      );
      await tester.pump(Motion.dawn);
      await tester.pump();
      expect(find.byType(NightBoard), findsNothing);
      expect(find.byType(DawnSky), findsNothing);
      expect(find.byType(TalkScreen), findsOneWidget);
      expect(_stillSun(), findsOneWidget, reason: 'the sun the dawn brought');
      // The seal stirs as it opens (a night not yet seen), then all is still.
      await tester.pump(SealedNote.stirTime);
      expect(tester.hasRunningAnimations, isFalse);
      await s.close(tester);
    });

    testWidgets('the night folds away top down, its button first, and the '
        'talk stands up bottom first', (tester) async {
      _phone(tester);
      final s = await _atNight(tester);
      s.answerMe(recordedMe('me_discussion_choose_seer'));
      s.resume();
      await _begun(tester, find.byType(TalkScreen));
      final night = find.byType(NightBoard);
      final talk = find.byType(TalkScreen);
      Finder button(Finder screen) =>
          find.descendant(of: screen, matching: find.byType(PrimaryButton));
      Finder banner(Finder screen) =>
          find.descendant(of: screen, matching: find.byType(ClockBanner));
      Finder part(Finder screen, Object name) => find.descendant(
        of: screen,
        matching: find.byWidgetPredicate(
          (w) => w is ChangePart && w.name == name,
        ),
      );
      await tester.pump(Motion.foldStagger + _ms * 60);
      final header = _look(tester, banner(night));
      final foot = _look(tester, button(night));
      expect(foot.height, lessThan(header.height), reason: 'its button first');
      final row = _look(tester, part(night, ScreenPart.row(0)));
      expect(header.height, lessThan(row.height), reason: 'then top down');
      await tester.pump(Motion.dawnStand - Motion.foldStagger);
      expect(
        _look(tester, part(talk, ScreenPart.board)).height,
        greaterThan(0),
        reason: 'the board stands first, as one piece',
      );
      expect(_look(tester, part(talk, ScreenPart.board)).alpha, 1);
      expect(_look(tester, part(talk, ScreenPart.row(0))).height, 0);
      await tester.pump(Motion.dawnCards - Motion.dawnStand + _ms * 60);
      expect(
        _look(tester, banner(talk)).height,
        lessThan(_look(tester, part(talk, ScreenPart.row(0))).height),
        reason: 'the talk stands bottom first',
      );
      await tester.pump(Motion.dawn);
      await s.close(tester);
    });

    testWidgets('the talk\'s button takes a touch from the dawn\'s first '
        'frame, and has stood where it rests, whole, by main\'s act time, '
        'while the talk\'s other parts still stand', (tester) async {
      _phone(tester);
      final s = await _atNight(tester);
      s.answerMe(recordedMe('me_discussion_choose_seer'));
      s.resume();
      await _begun(tester, find.byType(TalkScreen));
      final ready = find.descendant(
        of: find.byType(TalkScreen),
        matching: find.byType(PrimaryButton),
      );
      final rest = tester.getRect(ready);
      final box = tester.renderObject<RenderBox>(ready);
      final hit = HitTestResult();
      tester.binding.hitTestInView(hit, rest.center, tester.view.viewId);
      expect(hit.path.any((entry) => entry.target == box), isTrue);
      final stood = Motion.footFirst + Motion.standUp;
      expect(stood.inMilliseconds, lessThanOrEqualTo(ActTime.main()['dawn']!));
      await tester.pump(stood);
      expect(_look(tester, ready).height, 1, reason: 'stood');
      expect(tester.getRect(ready), rest, reason: 'a part stands in place');
      expect(_inkOf(tester, ready), 1, reason: 'standing, all ink');
      expect(
        _look(tester, _talkBanner()).height,
        lessThan(1),
        reason: 'the rest of the talk still to stand',
      );
      s.answerPost('/ready/', 'game/ready_talk');
      await pressAtLikeAFinger(tester, rest.center);
      await tester.pump(_ms * 20);
      expect(s.posts('/ready/'), 1, reason: 'stood: the first tap presses');
      await s.close(tester);
    });

    testWidgets('a tap on the talk\'s button before it has stood settles the '
        'dawn and is its press', (tester) async {
      final s = await _atNight(tester);
      s.answerMe(recordedMe('me_discussion_choose_villager'));
      s.resume();
      await _begun(tester, find.byType(TalkScreen));
      await tester.pump(Motion.footFirst - _ms * 10);
      expect(find.byType(NightBoard), findsOneWidget, reason: 'mid-dawn');
      s.answerPost('/ready/', 'game/ready_talk');
      final ready = find.descendant(
        of: find.byType(TalkScreen),
        matching: find.byType(PrimaryButton),
      );
      final at = tester.getCenter(ready);
      await pressAtLikeAFinger(tester, at);
      expect(
        find.byType(NightBoard),
        findsNothing,
        reason: 'the touch settled the dawn',
      );
      expect(find.byType(DawnSky), findsNothing);
      expect(tester.widget<PrimaryButton>(ready).label, CommonCopy.readyDone);
      await tester.pump(_ms * 20);
      expect(s.posts('/ready/'), 1, reason: 'no tap is lost');
      await s.close(tester);
    });

    testWidgets('the table answering before /me/: the dawn plays through '
        'onto the talk\'s own waiting frame, whole, and the talk comes in '
        'place', (tester) async {
      _phone(tester);
      final s = await _atNight(tester);
      final held = s.http.hold(
        method: 'GET',
        path: '/onuw/games/${s.gameId}/me/',
      );
      s.answerMe(recordedMe('me_discussion_choose_seer'));
      s.resume();
      // The talk's own banner and headline, no number yet. The night board
      // leaving has its own banner: the talk's is the one with the talk's
      // headline.
      await _begun(tester, _talkBanner());
      expect(find.byType(TalkScreen), findsNothing, reason: '/me/ is held');
      expect(find.byType(NightBoard), findsOneWidget, reason: 'leaving');
      await tester.pump(Motion.dawn + _ms);
      await tester.pump();
      expect(find.byType(DawnSky), findsNothing, reason: 'never waits');
      expect(find.byType(NightBoard), findsNothing);
      expect(find.byType(TalkWait), findsOneWidget);
      expect(_look(tester, _talkBanner()).height, 1, reason: 'whole');
      expect(_stillSun(), findsOneWidget, reason: 'the sun at rest');
      held.releaseAll();
      await tester.pump(_ms * 60);
      expect(find.byType(TalkScreen), findsOneWidget, reason: 'in place');
      await s.close(tester);
    });

    testWidgets('while the talk\'s /me/ loads its sky has no number (the '
        'table does not know where the talk is), and the talk then brings '
        'its clock', (tester) async {
      _phone(tester);
      final s = await _atNight(tester);
      final held = s.http.hold(
        method: 'GET',
        path: '/onuw/games/${s.gameId}/me/',
      );
      s.answerMe(recordedMe('me_discussion_choose_seer'));
      s.resume();
      await _begun(tester, _talkBanner());
      Finder clock() => _talkBanner(timed: true);
      expect(find.byType(TalkScreen), findsNothing, reason: '/me/ is held');
      expect(clock(), findsNothing, reason: 'no number drawn at the start');
      await tester.pump(_ms * 100);
      expect(clock(), findsNothing);
      held.releaseAll();
      await tester.pump(_ms * 60);
      expect(find.byType(TalkScreen), findsOneWidget);
      expect(clock(), findsOneWidget, reason: 'the one clock');
      await tester.pump(Motion.dawn);
      await tester.pump();
      expect(clock(), findsOneWidget);
      await s.close(tester);
    });

    testWidgets('no frame leaves a gap anywhere in the window', (tester) async {
      _phone(tester);
      final s = await _atNight(tester);
      s.answerMe(recordedMe('me_discussion_choose_seer'));
      s.resume();
      await _begun(tester, find.byType(TalkScreen));
      await _noGaps(tester, Motion.dawn);
      await s.close(tester);
    });

    for (final late in [null, _ms * 201, _ms * 600, _ms * 3000]) {
      testWidgets('one disc at a time, each behind the roofs when it goes or '
          'comes, and no part of the talk cuts in '
          '(${late == null ? 'the talk with the table\'s word' : 'the talk '
                    '${late.inMilliseconds} ms late'})', (tester) async {
        _phone(tester);
        final s = await _atNight(tester);
        final hold = late != null
            ? s.http.hold(method: 'GET', path: '/onuw/games/${s.gameId}/me/')
            : null;
        s.answerMe(recordedMe('me_discussion_choose_seer'));
        s.resume();
        await _begun(
          tester,
          late != null ? _talkBanner() : find.byType(TalkScreen),
        );
        await _walkDawn(tester, held: hold, release: late ?? Duration.zero);
        hold?.releaseAll();
        await tester.pump(_ms * 60);
        expect(find.byType(TalkScreen), findsOneWidget);
        await s.close(tester);
      });
    }

    testWidgets('with reduce motion it is a cut to the talk with its still '
        'sun', (tester) async {
      final s = await _atNight(tester, still: true);
      s.answerMe(recordedMe('me_discussion_choose_villager'));
      s.resume();
      await _begun(tester, find.byType(TalkScreen));
      expect(find.byType(DawnSky), findsNothing, reason: 'no stage');
      expect(find.byType(NightBoard), findsNothing, reason: 'a cut');
      expect(_stillSun(), findsOneWidget);
      await s.close(tester);
    });
  });

  group('the dusk: the deal to the night', () {
    testWidgets(
      'the moon is lowered into its sky after the sheet has landed: '
      'still moving against the plate when the sheet is within 2 px of rest',
      (tester) async {
        _phone(tester);
        final s = await _atTable(tester);
        s.answerMe(recordedMe('me_look_stage'));
        s.resume();
        await _begun(tester, find.byType(YourCardScreen));
        final art = SkinId.fallback.skin.art;
        final scene = art.layeredScene(LayeredSceneId.nightVillage);
        Finder layer(String file) => find.byWidgetPredicate(
          (w) =>
              w is Image &&
              w.image is ResizeImage &&
              ((w.image as ResizeImage).imageProvider as AssetImage).assetName
                  .endsWith('/$file.webp'),
        );
        final moon = scene.files.firstWhere((l) => l.file == 'moon');
        final plate = scene.files.firstWhere((l) => l.file == 'village_plate');
        final scale =
            tester.getSize(layer('village_plate')).width / plate.size.width;
        // Where the moon lies against the plate, less where it rests.
        double away() =>
            (tester.getTopLeft(layer('moon')) -
                    tester.getTopLeft(layer('village_plate')) -
                    (moon.anchor - plate.anchor) * scale)
                .distance;
        // How far the sheet (the card's screen) is from where it lands, in px.
        double sheet() =>
            tester
                .widget<SlideTransition>(
                  find
                      .ancestor(
                        of: find.byType(YourCardScreen),
                        matching: find.byType(SlideTransition),
                      )
                      .first,
                )
                .position
                .value
                .dy
                .abs() *
            844;
        expect(away(), closeTo(moon.from.distance * scale, 0.5));
        var passed = 0;
        while (sheet() > 2 && passed < 500) {
          await tester.pump(_ms * 5);
          passed += 5;
        }
        expect(passed, lessThan(Motion.scene.inMilliseconds));
        final landed = away();
        expect(
          landed,
          greaterThan(10),
          reason: 'the sheet is down and the moon is still coming',
        );
        await tester.pump(_ms * 50);
        expect(away(), lessThan(landed - 5), reason: 'and it keeps moving');
        // It starts after the sheet is down to the eye, not with it: at the
        // first frames it has not begun (it is where it started).
        await tester.pump(Motion.scene);
        expect(away(), closeTo(0, 0.01), reason: 'then it rests');
        await s.close(tester);
      },
    );

    testWidgets('runs for Motion.scene, the table sinking off the card, '
        'and finishes', (tester) async {
      final s = await _atTable(tester);
      s.answerMe(recordedMe('me_look_stage'));
      s.resume();
      await _begun(tester, find.byType(YourCardScreen));
      expect(find.byType(AtTableScreen), findsOneWidget, reason: 'leaving');
      expect(_sceneArt, findsOneWidget, reason: 'the paper edge');
      await tester.pump(Motion.settle + const Duration(milliseconds: 40));
      expect(find.byType(AtTableScreen), findsOneWidget);
      await tester.pump(Motion.scene);
      await tester.pump();
      expect(find.byType(AtTableScreen), findsNothing);
      expect(_sceneArt, findsNothing);
      await s.close(tester);
    });

    testWidgets('the Ready button is uncovered by 60% of the scene', (
      tester,
    ) async {
      final s = await _atTable(tester);
      s.answerMe(recordedMe('me_look_stage'));
      s.resume();
      await _begun(tester, find.byType(YourCardScreen));
      await _buttonShownBy(
        tester,
        button: find.descendant(
          of: find.byType(YourCardScreen),
          matching: find.byType(PrimaryButton),
        ),
        share: 0.6,
      );
      await tester.pump(Motion.scene);
      await s.close(tester);
    });

    testWidgets('the table answering before /me/: the night still comes down '
        'on the card\'s own frame, and the card arrives into the scene', (
      tester,
    ) async {
      // A phone that has not read this game yet: at its table (02), the
      // game's `/me/` never fetched.
      final s = await ShellSetup.pump(
        tester,
        recordedMe('me_look_stage'),
        holdMe: true,
      );
      await s.settle(tester);
      final code = s.me['lobby_code'] as String;
      s.answerLobby(code);
      s.answerTable(serverMyTable(code: code, isHost: true));
      s.resume();
      await s.settle(tester);
      await s.settle(tester);
      expect(find.byType(AtTableScreen), findsOneWidget);
      final held = s.http.hold(
        method: 'GET',
        path: '/onuw/games/${s.gameId}/me/',
      );
      s.answerMe(recordedMe('me_look_stage'));
      s.resume();
      // The card's own frame, its village and headline, no card yet.
      await _begun(tester, find.text(CardCopy.headline));
      expect(find.byType(YourCardScreen), findsNothing, reason: '/me/ held');
      expect(find.byType(FaceDownCard), findsNothing);
      expect(find.byType(AtTableScreen), findsOneWidget, reason: 'leaving');
      expect(_sceneArt, findsOneWidget);
      await tester.pump(_ms * 100);
      held.releaseAll();
      await tester.pump(_ms * 60);
      expect(find.byType(YourCardScreen), findsOneWidget, reason: 'arrived');
      expect(_sceneArt, findsOneWidget, reason: 'into the scene that runs');
      await tester.pump(Motion.scene);
      await tester.pump();
      expect(find.byType(AtTableScreen), findsNothing);
      expect(_sceneArt, findsNothing);
      await s.close(tester);
    });

    testWidgets('no frame leaves a gap anywhere in the window', (tester) async {
      _phone(tester);
      final s = await _atTable(tester);
      s.answerMe(recordedMe('me_look_stage'));
      s.resume();
      await _begun(tester, find.byType(YourCardScreen));
      await _noGaps(tester);
      await s.close(tester);
    });

    testWidgets('with reduce motion it is a cut', (tester) async {
      final s = await _atTable(tester, still: true);
      s.answerMe(recordedMe('me_look_stage'));
      s.resume();
      await _begun(tester, find.byType(YourCardScreen));
      expect(find.byType(AtTableScreen), findsNothing);
      expect(_sceneArt, findsNothing);
      await s.close(tester);
    });
  });

  testWidgets('opened in an open night window, the board comes in where its '
      'wait stood, with no fade', (tester) async {
    final s = await ShellSetup.pump(
      tester,
      recordedMe('me_choose_prompt_seer'),
      learned: const {Cue.hold},
      holdMe: true,
      before: (s) => s.answerNightResultsSeen(),
    );
    for (var i = 0; i < 4; i++) {
      await tester.pump(Motion.settle);
    }
    expect(find.byType(NightBoard), findsNothing, reason: 'its wait');
    expect(find.byType(NightScreen), findsOneWidget, reason: 'its frame');
    s.meReplies!.releaseAll();
    for (var i = 0; i < 10 && find.byType(NightBoard).evaluate().isEmpty; i++) {
      await tester.pump(_ms * 16);
    }
    expect(find.byType(NightBoard), findsOneWidget);
    expect(find.byType(NightScreen), findsOneWidget, reason: 'no wait fading');
    await s.close(tester);
  });

  group('every other change of screen is still a crossfade', () {
    testWidgets('talk to vote (day to day)', (tester) async {
      final s = await ShellSetup.pump(
        tester,
        recordedMe('me_talk_ready'),
        before: (s) => s.answerNightResultsSeen(),
      );
      await s.settle(tester);
      expect(find.byType(TalkScreen), findsOneWidget);
      s.answerMe(recordedMe('me_voting_unpicked'));
      s.resume();
      await _begun(tester, find.byType(VoteScreen));
      expect(find.byType(TalkScreen), findsOneWidget, reason: 'leaving');
      expect(_sceneArt, findsNothing);
      await tester.pump(Motion.settle + _ms * 3);
      await tester.pump();
      expect(find.byType(TalkScreen), findsNothing);
      expect(find.byType(VoteScreen), findsOneWidget);
      await s.close(tester);
    });

    testWidgets('vote to the end board (no wipe, decided 22 Nov 2026)', (
      tester,
    ) async {
      final results = recordedResults('results_doppelganger');
      final s = await ShellSetup.pump(
        tester,
        recordedMe('me_voting_locked'),
        learned: Cue.values.toSet(),
        before: (s) => s.answerResults(results),
      );
      await s.settle(tester);
      expect(find.byType(VoteScreen), findsOneWidget);
      s.answerMe(resultsMeFor(results, viewer: 'Ben', host: 'Ana'));
      s.resume();
      await _begun(tester, find.byType(EndScreen));
      expect(find.byType(VoteScreen), findsOneWidget, reason: 'leaving');
      expect(_sceneArt, findsNothing);
      await tester.pump(Motion.settle + _ms * 3);
      await tester.pump();
      expect(find.byType(VoteScreen), findsNothing);
      await s.close(tester);
    });

    testWidgets('04 to the night board (night to night): the board fades '
        'in while the card is carried, no wipe', (tester) async {
      final s = await ShellSetup.pump(tester, recordedMe('me_look_ready'));
      await s.settle(tester);
      s.answerMe(recordedMe('me_choose_prompt_seer'));
      s.resume();
      await _begun(tester, find.byType(NightBoard));
      expect(_sceneArt, findsNothing);
      await tester.pump(Motion.carry + _ms * 3);
      await tester.pump();
      expect(find.byType(YourCardScreen), findsNothing);
      await s.close(tester);
    });
  });
}

/// The talk's clock banner (the night board leaving has its own); with
/// [timed], only one that counts down.
Finder _talkBanner({bool timed = false}) => find.byWidgetPredicate(
  (w) =>
      w is ClockBanner &&
      w.title == TalkCopy.headline &&
      (!timed || w.countdown != null),
);
