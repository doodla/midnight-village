import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/feel/part_mark.dart';
import 'package:midnight_village/design_system/feel/phase_change.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/night/night_board.dart';
import 'package:midnight_village/design_system/primitives/sealed_note.dart';
import 'package:midnight_village/design_system/primitives/sky_stage.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_screen.dart';
import 'package:midnight_village/features/game/presentation/shell/waits.dart';

import '../../../helpers/shell_setup.dart';

/// What the dawn asks of the compositor in each frame, through the real
/// shell: every part that moves is a kept layer, only moved and scaled. No
/// frame has a clip path or a mask layer, nor a filter layer the screens do
/// not have at rest; a part's face and a screen's ground are drawn at most
/// once while they move, the first frame they show, and a face once more
/// the frame its screen takes it back, every part at rest.
const _ms = Duration(milliseconds: 1);

/// The layers of a frame by kind, and each picture's kept layer.
class _Frame {
  _Frame(WidgetTester tester) {
    final view = tester.binding.renderViews.first;
    final owners = <Layer, RenderObject>{};
    void own(RenderObject node) {
      if (node.isRepaintBoundary && node.debugLayer != null) {
        owners[node.debugLayer!] = node;
      }
      node.visitChildren(own);
    }

    view.visitChildren(own);
    void walk(Layer layer, RenderObject owner) {
      final here = owners[layer] ?? owner;
      final kind = switch (layer) {
        ClipRectLayer() => 'clipRect',
        ClipRRectLayer() => 'clipRRect',
        ClipRSuperellipseLayer() => 'clipRSuperellipse',
        ClipPathLayer() => 'clipPath',
        OpacityLayer() => 'opacity',
        TransformLayer() => 'transform',
        PictureLayer() => 'picture',
        ShaderMaskLayer() => 'mask',
        ImageFilterLayer() ||
        BackdropFilterLayer() ||
        ColorFilterLayer() => 'filter',
        _ => null,
      };
      if (kind != null) counts[kind] = (counts[kind] ?? 0) + 1;
      if (layer case PictureLayer(:final picture?)) pictures[picture] = here;
      if (layer is ContainerLayer) {
        for (var at = layer.firstChild; at != null; at = at.nextSibling) {
          walk(at, here);
        }
      }
    }

    walk(view.debugLayer!, view);
  }

  final counts = <String, int>{};
  final pictures = <ui.Picture, RenderObject>{};

  int count(String kind) => counts[kind] ?? 0;

  int get clips =>
      count('clipRect') +
      count('clipRRect') +
      count('clipRSuperellipse') +
      count('clipPath');

  /// The kept layers that drew a picture this frame the one before lacks.
  Iterable<RenderObject> fresh(_Frame before) => {
    for (final MapEntry(:key, :value) in pictures.entries)
      if (!before.pictures.containsKey(key)) value,
  };

  @override
  String toString() => 'clips $clips, layers $counts';
}

RenderPartedScreen? _screenOf(RenderObject node) {
  for (RenderObject? at = node.parent; at != null; at = at.parent) {
    if (at is RenderPartedScreen) return at;
  }
  return null;
}

/// A part's kept face, or a screen's ground: what the change moves whole.
bool _moved(RenderObject owner) =>
    owner.parent is RenderPartMark || owner.parent is RenderPartedScreen;

Future<ShellSetup> _atNight(WidgetTester tester) async {
  tester.view.physicalSize = const Size(412, 915);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final s = await ShellSetup.pump(
    tester,
    recordedMe('me_choose_prompt_seer'),
    learned: const {Cue.hold, Cue.myNight, Cue.nightChoose},
    before: (s) => s.answerNightResultsSeen(),
  );
  await s.settle(tester);
  expect(find.byType(NightBoard), findsOneWidget);
  return s;
}

Future<void> _begun(WidgetTester tester, Finder screen) async {
  for (var i = 0; i < 40 && screen.evaluate().isEmpty; i++) {
    await tester.pump(const Duration(milliseconds: 5));
  }
  expect(screen, findsOneWidget);
  await tester.pump();
}

void main() {
  testWidgets('every frame of the dawn: no clip path or mask layer, no '
      'filter the screens lack at rest; a part is drawn once', (tester) async {
    final s = await _atNight(tester);
    final night = _Frame(tester);
    s.answerMe(recordedMe('me_discussion_choose_seer'));
    s.resume();
    await _begun(tester, find.byType(TalkScreen));
    final frames = <int, _Frame>{0: _Frame(tester)};
    for (var at = 16; at < Motion.dawn.inMilliseconds; at += 16) {
      await tester.pump(_ms * 16);
      // Landed: the envelope opens for the Seer's card, a motion of its own.
      final note = find.byType(SealedNote).evaluate().firstOrNull?.widget;
      if (note is SealedNote && note.open) {
        expect(at, greaterThan(Motion.dawn.inMilliseconds - 100));
        break;
      }
      frames[at] = _Frame(tester);
    }
    await tester.pump(Motion.dawn);
    final talk = _Frame(tester);
    final filters = [night.count('filter'), talk.count('filter')];
    final drawn = <RenderObject, List<int>>{};
    final log = StringBuffer();
    for (final MapEntry(key: at, value: frame) in frames.entries) {
      final fresh = at == 0 ? <RenderObject>[] : frame.fresh(frames[at - 16]!);
      for (final owner in fresh.where(_moved)) {
        (drawn[owner] ??= []).add(at);
      }
      log.writeln('$at ms: $frame, ${fresh.length} kept layers drawn');
      expect(frame.count('clipPath'), 0, reason: '$at ms');
      expect(frame.count('mask'), 0, reason: '$at ms');
      expect(
        frame.count('filter'),
        lessThanOrEqualTo(filters.reduce((a, b) => a > b ? a : b)),
        reason: '$at ms: a filter only where a screen has one at rest',
      );
    }
    expect(drawn, isNotEmpty, reason: 'the talk draws its parts as they land');
    final grounds = {
      for (final MapEntry(key: owner, value: times) in drawn.entries)
        if (owner.parent case final RenderPartedScreen screen) screen: times,
    };
    for (final MapEntry(key: owner, value: times) in drawn.entries) {
      final back = owner.parent is RenderPartMark
          ? grounds[_screenOf(owner)] ?? const <int>[]
          : const <int>[];
      expect(
        times.where((at) => !back.contains(at)).length,
        lessThanOrEqualTo(1),
        reason: '$owner drawn again as it moves: $times',
      );
    }
    // ignore: avoid_print
    print('$log\nat rest: night $night, talk $talk');
    await s.close(tester);
  });

  testWidgets('the talk\'s data late: the dawn lands on the talk\'s waiting '
      'frame, no clip in it', (tester) async {
    final s = await _atNight(tester);
    final held = s.http.hold(
      method: 'GET',
      path: '/onuw/games/${s.gameId}/me/',
    );
    s.answerMe(recordedMe('me_discussion_choose_seer'));
    s.resume();
    await tester.pump(_ms * 40);
    await tester.pump(Motion.dawn + _ms);
    expect(find.byType(SkyStage), findsNothing);
    expect(find.byType(TalkWait), findsOneWidget);
    final landed = _Frame(tester);
    expect(landed.count('clipPath'), 0);
    expect(landed.count('mask'), 0);
    // ignore: avoid_print
    print('held, landed on the wait: $landed');
    held.releaseAll();
    await tester.pump(Motion.dawn * 2);
    await s.close(tester);
  });
}
