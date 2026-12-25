import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/feel/part_mark.dart';
import 'package:midnight_village/design_system/feel/phase_change.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/night/night_board.dart';
import 'package:midnight_village/design_system/primitives/art_picture.dart';
import 'package:midnight_village/design_system/primitives/art_precache.dart';
import 'package:midnight_village/design_system/primitives/clock_banner.dart';
import 'package:midnight_village/design_system/primitives/mood.dart';
import 'package:midnight_village/design_system/primitives/scene_switcher.dart';
import 'package:midnight_village/design_system/primitives/sky_stage.dart';
import 'package:midnight_village/design_system/skin/skin_id.dart';
import 'package:midnight_village/features/game/presentation/shell/waits.dart';
import 'package:midnight_village/features/game/presentation/shell/your_card_screen.dart';
import 'package:midnight_village/features/lobby/presentation/at_table_screen.dart';

import '../../../helpers/contract/server_json.dart' show serverMyTable;
import '../../../helpers/frame_pixels.dart';
import '../../../helpers/mock_http_client.dart' show HeldReplies;
import '../../../helpers/name_pieces.dart';
import '../../../helpers/pump_skinned.dart';
import '../../../helpers/real_wait.dart';
import '../../../helpers/shell_setup.dart';

/// The nightfall through the real shell, as the dawn is held
/// (scene_shell_test.dart): the deal (02) folds away over its own stage
/// ([Motion.nightfall]), the table's evening ebbs to night with no sun, the
/// moon rises and rests behind 04's card, which stands first; the rest of
/// 04 stands bottom up, its header last. It never waits for 04's data.
const _ms = Duration(milliseconds: 1);

Future<void> _begun(WidgetTester tester, Finder screen) async {
  for (var i = 0; i < 40 && screen.evaluate().isEmpty; i++) {
    await tester.pump(const Duration(milliseconds: 5));
  }
  expect(screen, findsOneWidget);
  await tester.pump();
}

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

Future<ShellSetup> _atTable(WidgetTester tester) async {
  _phone(tester);
  final s = await ShellSetup.pump(tester, recordedMe('me_look_stage'));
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
  s.hearsTheDeal(tester);
  return s;
}

void _deal(ShellSetup s) => s
  ..answerMe(recordedMe('me_look_stage'))
  ..resume();

final Finder _card = find.byWidgetPredicate(
  (w) => w is YourCardScreen || w is CardWait,
);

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

Finder _part(Finder screen, Object name) => find.descendant(
  of: screen,
  matching: find.byWidgetPredicate((w) => w is ChangePart && w.name == name),
);

Finder _banner(Finder screen) =>
    find.descendant(of: screen, matching: find.byType(ClockBanner));

/// How much of 04's ground is drawn now.
double _cardGround(WidgetTester tester) {
  if (_card.evaluate().isEmpty) return 0;
  final scope = _card
      .evaluate()
      .first
      .getInheritedWidgetOfExactType<ChangeScope>();
  return scope?.ground?.value ?? 1;
}

/// Every sun and moon the stage (and any part of it over the screens) draws
/// now, by name, with its box's top
/// against the left roofs (above them: less than 0) and its box.
List<(String, double, Rect)> _discs(WidgetTester tester) {
  final stage = find.byType(SkyStage);
  if (stage.evaluate().isEmpty) return [];
  final art = SkyStage.art(SkinId.fallback.skin);
  final names = {art[0].$1.path: 'moon', art[1].$1.path: 'sun'};
  final box = tester.getRect(stage.first);
  final scale = math.max(
    box.width / SkyStage.design.width,
    box.height / SkyStage.design.height,
  );
  final line =
      box.bottom - (SkyStage.design.height - SkyStage.leftRoofLine) * scale;
  return [
    for (final element in find.byType(ArtPicture).evaluate())
      if ((element.widget as ArtPicture).tint == null)
        if (names[(element.widget as ArtPicture).image.path] case final name?)
          if (MatrixUtils.transformRect(
                (element.renderObject! as RenderBox).getTransformTo(null),
                Offset.zero & (element.renderObject! as RenderBox).size,
              )
              case final rect)
            (name, rect.top - line, rect),
  ];
}

/// Where [element]'s box is drawn on the window.
Rect _drawnAt(Element element) {
  final box = element.renderObject! as RenderBox;
  return MatrixUtils.transformRect(
    box.getTransformTo(null),
    Offset.zero & box.size,
  );
}

/// 04's card and whether it stands whole.
(Rect, bool)? _cardBoard(WidgetTester tester) {
  final board = _part(_card, ScreenPart.board);
  if (board.evaluate().isEmpty) return null;
  final look = _look(tester, board);
  return (
    tester.getRect(board),
    !look.moving && look.height >= 1 - 1e-6 && look.alpha >= 1,
  );
}

Map<String, PartLook> _arriving(WidgetTester tester) => _marks(tester, _card);

/// How each part [of] marks looks now, by name and place.
Map<String, PartLook> _marks(WidgetTester tester, Finder of) {
  if (of.evaluate().isEmpty) return {};
  final (screen, _) = _screenOf(tester, of);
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

/// Walks the nightfall begun now to its end, [step] a frame, 04's `/me/`
/// let go after [release] when held: no sun ever; the moon alone, 04's
/// ground counted, out of sight behind the roofs as it comes, on its arc
/// (always on to the right, up to its top and then only down into its rest,
/// never a jump); gone only once 04's card stands whole in front of it,
/// before the header stands. No part of 04 cuts in; its ground comes after
/// its card and header are upright. Onto 04's waiting frame ([home]) the
/// moon is never gone: from its rest it goes on, with no jump, to the
/// frame's own moon and ends exactly on it.
Future<void> _walkNightfall(
  WidgetTester tester, {
  HeldReplies? held,
  Duration release = Duration.zero,
  Duration step = const Duration(milliseconds: 4),
  bool home = false,
}) async {
  const frame = Duration(milliseconds: 16);
  var before = _arriving(tester);
  var discs = {for (final (name, _, _) in _discs(tester)) name};
  expect(discs, isEmpty, reason: 'no sun in the table\'s evening');
  var at = Duration.zero;
  final stood = <String>{};
  final upright = <String>{};
  final drawn = <(Duration, String, double, Rect)>[];
  final turns = <(String, Duration, Duration)>[];
  Duration? headerUp;
  bool whole(PartLook look) =>
      !look.moving && look.height >= 1 && look.alpha >= 1;
  bool absent(PartLook? look) =>
      look == null || look.height <= 0 || look.alpha <= 0;
  while (find.byType(SkyStage).evaluate().isNotEmpty) {
    if (held != null && at >= release) {
      held.releaseAll();
      held = null;
    }
    await tester.pump(step);
    at += step;
    final drawnNow = _discs(tester);
    final now = {for (final (name, _, _) in drawnNow) name};
    expect(now.contains('sun'), isFalse, reason: 'no sun at $at');
    final ground = _cardGround(tester);
    final staged = find.byType(SkyStage).evaluate().isNotEmpty;
    if (discs.contains('moon') && !now.contains('moon') && staged) {
      expect(home, isFalse, reason: 'the moon stays to its home: $at');
      final (_, _, _, last) = drawn.lastWhere((d) => d.$2 == 'moon');
      final (board, standing) = _cardBoard(tester)!;
      expect(standing, isTrue, reason: 'the card stands whole by $at');
      expect(
        board.inflate(0.5).contains(last.topLeft) &&
            board.inflate(0.5).contains(last.bottomRight),
        isTrue,
        reason: 'the card covers the moon at $at: $last in $board',
      );
    }
    if (!home) {
      expect(
        drawnNow.length + (ground > 0 ? 1 : 0),
        lessThanOrEqualTo(1),
        reason: '$at: $drawnNow, 04\'s ground at $ground',
      );
    }
    if (staged) {
      for (final (name, edge, rect) in drawnNow) {
        drawn.add((at, name, edge, rect));
      }
      for (final name in {...discs, ...now}) {
        if (!discs.contains(name)) turns.add((name, at, at + frame));
        if (!now.contains(name)) turns.add((name, at - frame, at));
      }
    }
    discs = now;
    final looks = _arriving(tester);
    for (final MapEntry(key: part, value: look) in looks.entries) {
      final name = part.split(' at ').first;
      if (look.moving) stood.add(name);
      if (look.moving && part.startsWith('${ScreenPart.header}')) {
        headerUp ??= at;
      }
      if (stood.contains(name) && look.height >= 1 - 1e-6 && look.alpha >= 1) {
        upright.add(name);
      }
      if (absent(before[part])) {
        expect(whole(look), isFalse, reason: '$part cuts in at $at');
      }
    }
    if (ground > 0 && _part(_card, ScreenPart.board).evaluate().isNotEmpty) {
      expect(
        upright,
        containsAll(['${ScreenPart.board}', '${ScreenPart.header}']),
        reason: '04\'s ground at $at comes after its card and header',
      );
    }
    before = looks;
    expect(at, lessThan(Motion.nightfall * 4), reason: 'the nightfall ends');
  }
  expect(
    [for (final (name, _, _) in turns) name],
    home ? ['moon'] : ['moon', 'moon'],
    reason: home ? 'the moon comes and stays' : 'the moon comes, the moon goes',
  );
  final (_, comes, risen) = turns.first;
  final (_, _, moonGoes) = turns.last;
  final rests = Motion.nightfall * Motion.moonHome.begin;
  for (final (time, _, edge, _) in drawn) {
    if (time >= comes && time <= risen) {
      expect(edge, greaterThanOrEqualTo(0), reason: 'the moon at $time');
    }
  }
  final all = [for (final (time, _, _, rect) in drawn) (time, rect)];
  for (var i = 1; i < all.length; i++) {
    final (time, now) = all[i];
    final (_, was) = all[i - 1];
    expect(
      (now.center - was.center).distance,
      lessThan(Space.lg),
      reason: '$time',
    );
    expect((now.width - was.width).abs(), lessThan(Space.xs), reason: '$time');
  }
  final centres = [
    for (final (time, rect) in all)
      if (time <= rests) (time, rect.center),
  ];
  var sinking = false;
  for (var i = 1; i < centres.length; i++) {
    final (time, now) = centres[i];
    final (_, was) = centres[i - 1];
    expect(now.dx, greaterThanOrEqualTo(was.dx - 1e-6), reason: '$time');
    if (now.dy > was.dy + 1e-6) sinking = true;
    if (sinking) {
      expect(now.dy, greaterThanOrEqualTo(was.dy - 1e-6), reason: '$time');
    }
  }
  final top = centres.map((c) => c.$2.dy).reduce(math.min);
  expect(
    centres.last.$2.dy - top,
    inInclusiveRange(1, Space.xl * 2),
    reason: 'a high arc that eases a little way down into its rest',
  );
  if (home) {
    final end = SkyStage.homeOf(
      SkinId.fallback.skin,
      MoonHome.backdrop,
      SkyStage.design,
      0,
    )!;
    final (_, last) = all.last;
    expect((last.center - end.center).distance, lessThan(1.5));
    expect((last.width - end.width).abs(), lessThan(1.5));
    final pictures = find.descendant(of: _card, matching: find.byType(Image));
    expect(
      [
        for (final e in pictures.evaluate())
          if ((_drawnAt(e).center - end.center).distance < 1.5) e,
      ],
      isNotEmpty,
      reason: 'the waiting frame draws its own moon where the moon ends',
    );
    return;
  }
  expect(moonGoes, lessThan(headerUp!), reason: 'before the header stands');
  expect(stood, containsAll(['${ScreenPart.foot}', '${ScreenPart.header}']));
}

/// The clip, mask and filter layers the frame drawn now asks for, by kind.
Map<String, int> _layers(WidgetTester tester) {
  final counts = {'clips': 0, 'masks': 0, 'filters': 0};
  void walk(Layer layer) {
    final kind = switch (layer) {
      ClipPathLayer() || ClipRectLayer() || ClipRRectLayer() => 'clips',
      ShaderMaskLayer() => 'masks',
      ImageFilterLayer() ||
      BackdropFilterLayer() ||
      ColorFilterLayer() => 'filters',
      _ => null,
    };
    if (kind != null) counts[kind] = counts[kind]! + 1;
    if (layer is ContainerLayer) {
      for (var at = layer.firstChild; at != null; at = at.nextSibling) {
        walk(at);
      }
    }
  }

  walk(tester.binding.renderViews.first.debugLayer!);
  return counts;
}

void main() {
  testWidgets('runs for Motion.nightfall over its own stage and finishes on '
      'the card, face down, with nothing of it left', (tester) async {
    final s = await _atTable(tester);
    _deal(s);
    await _begun(tester, find.byType(YourCardScreen));
    expect(find.byType(AtTableScreen), findsOneWidget, reason: 'leaving');
    expect(find.byType(SkyStage), findsOneWidget, reason: 'the stage');
    await tester.pump(Motion.settle + _ms * 40);
    expect(find.byType(AtTableScreen), findsOneWidget);
    await tester.pump(Motion.nightfall);
    await tester.pump();
    expect(find.byType(AtTableScreen), findsNothing);
    expect(find.byType(SkyStage), findsNothing);
    expect(find.byType(YourCardScreen), findsOneWidget);
    expect(find.text('Seer'), findsNothing, reason: 'face down');
    await s.close(tester);
  });

  testWidgets('the table folds flat; the card stands first, as one '
      'piece, then the rest bottom up, the header last', (tester) async {
    final s = await _atTable(tester);
    _deal(s);
    await _begun(tester, find.byType(YourCardScreen));
    final table = find.byType(AtTableScreen);
    final card = find.byType(YourCardScreen);
    await tester.pump(Motion.foldStagger + _ms * 60);
    final body = _look(tester, _part(table, ScreenPart.body));
    expect(body.height, inExclusiveRange(0, 1), reason: 'the table folds');
    await tester.pump(Motion.fold);
    for (final MapEntry(key: part, value: look) in _marks(
      tester,
      table,
    ).entries) {
      expect(look.height * look.alpha, 0, reason: '$part folded flat');
    }
    await tester.pump(Motion.nightStand - Motion.foldStagger - Motion.fold);
    final board = _look(tester, _part(card, ScreenPart.board));
    expect(board.height, greaterThan(0), reason: 'the card stands first');
    expect(board.alpha, 1, reason: 'as one piece');
    expect(_look(tester, _banner(card)).height, 0);
    await tester.pump(Motion.nightParts - Motion.nightStand + _ms * 60);
    expect(
      _look(tester, _banner(card)).height,
      lessThan(_look(tester, _part(card, ScreenPart.foot)).height),
      reason: 'bottom up',
    );
    expect(_look(tester, _banner(card)).height, 0, reason: 'the header last');
    await tester.pump(Motion.nightfall);
    await s.close(tester);
  });

  for (final late in [null, _ms * 201, _ms * 600, _ms * 3000]) {
    testWidgets('one disc at a time: no sun, the moon rises from behind the '
        'roofs on its arc and rests behind the standing card, or, the data '
        'late, becomes the village\'s own moon behind it; no part of '
        '04 cuts in (${late == null ? 'the card with the table\'s word' : '04 '
                  '${late.inMilliseconds} ms late'})', (tester) async {
      final s = await _atTable(tester);
      final hold = late != null
          ? s.http.hold(method: 'GET', path: '/onuw/games/${s.gameId}/me/')
          : null;
      _deal(s);
      await _begun(
        tester,
        late != null ? find.byType(CardWait) : find.byType(YourCardScreen),
      );
      await _walkNightfall(
        tester,
        held: hold,
        release: late ?? Duration.zero,
        home: late != null,
      );
      hold?.releaseAll();
      await tester.pump(_ms * 60);
      expect(find.byType(YourCardScreen), findsOneWidget);
      await s.close(tester);
    });
  }

  testWidgets('straight to the night board, where nothing stands over its '
      'rest, the moon is drawn to the end and ends on the board\'s own '
      'moon, under its header', (tester) async {
    final s = await _atTable(tester);
    s
      ..answerMe(recordedMe('me_choose_prompt_seer'))
      ..resume();
    final board = find.byType(NightBoard);
    await _begun(tester, board);
    var at = Duration.zero;
    Rect? last;
    var risen = false;
    while (find.byType(SkyStage).evaluate().isNotEmpty) {
      final discs = _discs(tester);
      expect(discs.length, lessThanOrEqualTo(1), reason: '$at: $discs');
      if (discs.isNotEmpty) {
        expect(discs.single.$1, 'moon');
        risen = true;
        last = discs.single.$3;
      } else {
        expect(risen, isFalse, reason: 'the moon never vanishes: $at');
      }
      await tester.pump(_ms * 8);
      at += _ms * 8;
      expect(at, lessThan(Motion.nightfall * 2), reason: 'it ends');
    }
    final home = SkyStage.homeOf(
      SkinId.fallback.skin,
      MoonHome.ground,
      SkyStage.design,
      0,
    )!;
    expect((last!.center - home.center).distance, lessThan(1.5));
    expect((last.width - home.width).abs(), lessThan(1.5));
    expect(
      last.overlaps(tester.getRect(_banner(board).first)),
      isTrue,
      reason: 'under the header',
    );
    await s.close(tester);
  });

  testWidgets('no frame leaves a gap anywhere in the window', (tester) async {
    final s = await _atTable(tester);
    _deal(s);
    await _begun(tester, find.byType(YourCardScreen));
    await _loadPictures(tester);
    for (var at = 0; at <= Motion.nightfall.inMilliseconds + 40; at += 40) {
      await _loadPictures(tester);
      final frame = await FramePixels.of(tester);
      expect(frame.unpainted, 0, reason: 'a gap at $at ms');
      await tester.pump(_ms * 40);
    }
    await s.close(tester);
  });

  testWidgets('every frame: no clip, mask or filter 02 and 04 lack at rest, '
      'none over the whole window, nothing faded over it; no word that is not on 02 or 04, and every name '
      'whole', (tester) async {
    final s = await _atTable(tester);
    final window = tester.view.physicalSize / tester.view.devicePixelRatio;
    Set<String> words() => {
      for (final e in find.byType(RichText).evaluate())
        (e.widget as RichText).text.toPlainText(),
    };
    final table = words();
    final frames = [_layers(tester)];
    _deal(s);
    await _begun(tester, find.byType(YourCardScreen));
    final seen = <String>{};
    for (var at = 0; at <= Motion.nightfall.inMilliseconds; at += 16) {
      seen.addAll(words());
      frames.add(_layers(tester));
      for (final node in tester.allRenderObjects) {
        if (node case RenderBox(
          hasSize: true,
          :final size,
        ) when size.width >= window.width && size.height >= window.height) {
          final over = switch (node) {
            RenderOpacity(:final opacity) => opacity < 1,
            RenderAnimatedOpacity(:final opacity) => opacity.value < 1,
            RenderShaderMask() || RenderClipPath() => true,
            _ => false,
          };
          expect(over, isFalse, reason: '$node over the window at $at ms');
        }
        if (node is RenderParagraph) {
          final text = node.text.toPlainText();
          if (sampleNames().any(text.contains)) {
            expect(node.didExceedMaxLines, isFalse, reason: '$text at $at');
          }
        }
      }
      await tester.pump(_ms * 16);
    }
    await tester.pump(Motion.nightfall);
    final rest = [frames.first, _layers(tester)];
    for (final (i, frame) in frames.indexed) {
      for (final MapEntry(key: kind, value: count) in frame.entries) {
        expect(
          count,
          lessThanOrEqualTo(math.max(rest[0][kind]!, rest[1][kind]!)),
          reason: '$kind at ${(i - 1) * 16} ms: only what 02 or 04 has at rest',
        );
      }
    }
    expect(seen.difference({...table, ...words()}), isEmpty);
    await s.close(tester);
  });

  testWidgets('the table has the nightfall\'s pictures decoded before the '
      'deal, at the size it draws them', (tester) async {
    PaintingBinding.instance.imageCache.clear();
    final s = await _atTable(tester);
    for (final (image, box) in SkyStage.art(SkinId.fallback.skin)) {
      final key = await tester.runAsync(
        () => image.decodedFor(box, 1).obtainKey(ImageConfiguration.empty),
      );
      expect(
        PaintingBinding.instance.imageCache.statusForKey(key!).tracked,
        isTrue,
        reason: image.path,
      );
    }
    await s.close(tester);
  });

  for (final (size, ratio) in const [
    (Size(360, 640), 2.0),
    (Size(360, 780), 3.0),
    (Size(412, 915), 2.625),
    (Size(1024, 1366), 2.0),
  ]) {
    testWidgets('the village decoded ahead for 04 is the whole of the one '
        'behind 05 and 06, at ${size.width.toInt()} x '
        '${size.height.toInt()} by $ratio', (tester) async {
      tester.view.physicalSize = size * ratio;
      tester.view.devicePixelRatio = ratio;
      addTearDown(tester.view.reset);
      final cache = PaintingBinding.instance.imageCache
        ..clear()
        ..clearLiveImages();
      await pumpSkinned(tester, const SizedBox.expand());
      final context = tester.element(find.byType(SizedBox).last);
      final more = <Object>[];
      debugPacedDecode = more.add;
      addTearDown(() => debugPacedDecode = null);

      SceneSwitcher.precacheHeader(context);
      await untilReal(
        tester,
        () => cache.currentSize > 0 && cache.pendingImageCount == 0,
        what: '04\'s village',
      );
      var done = false;
      unawaited(
        Mood.precache(context, MoodKind.night).then((_) => done = true),
      );
      await untilReal(tester, () => done, what: 'the night\'s village');
      expect(more, isEmpty, reason: 'nothing left to decode for 05 and 06');
      await tester.pumpWidget(const SizedBox());
    });
  }
}
