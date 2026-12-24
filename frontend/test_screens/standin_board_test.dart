// The stand-in board (`BOARD_STANDIN`), drawn and counted. The counts run both
// ways; what only the stand-in promises runs with
// `--dart-define=BOARD_STANDIN=true`. `STANDIN_OUT` names a folder for pictures.
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/presentation/shell/standin/standin_board.dart';
import 'package:midnight_village/design_system/standin/standin_art.dart';
import 'package:midnight_village/design_system/standin/standin_layout.dart';
import 'package:midnight_village/features/game/presentation/shell/standin/standin_middle.dart';
import 'package:midnight_village/design_system/standin/standin_rope.dart';
import 'package:midnight_village/design_system/standin/standin_sign.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_square.dart';

import '../test/helpers/component_sheet.dart' show holdDown;
import '../test/helpers/finger.dart';
import '../test/helpers/shell_setup.dart';
import '../test/helpers/sheet/sheet_data.dart' as sheet;
import 'standin_shots.dart';

Future<ShellSetup> _pump(WidgetTester tester, Map<String, dynamic> me) async {
  final setup = await ShellSetup.pump(
    tester,
    me,
    learned: Cue.values.toSet(),
    before: (s) => s.answerNightResultsSeen(),
  );
  await setup.settle(tester);
  return setup;
}

Map<String, dynamic> _ten(String name) => sheet.tenLong(sheet.recordedMe(name));

Map<String, int> _tree(WidgetTester tester) {
  var elements = 0, renders = 0, layers = 0, pictures = 0;
  void element(Element e) {
    elements++;
    if (e is RenderObjectElement) renders++;
    e.visitChildren(element);
  }

  void layer(Layer? l) {
    if (l == null) return;
    layers++;
    if (l is PictureLayer) pictures++;
    if (l is ContainerLayer) {
      for (var c = l.firstChild; c != null; c = c.nextSibling) {
        layer(c);
      }
    }
  }

  tester.binding.rootElement!.visitChildren(element);
  layer(tester.binding.renderViews.first.debugLayer);
  return {
    'elements': elements,
    'renderObjects': renders,
    'layers': layers,
    'pictureLayers': pictures,
  };
}

void main() {
  for (final (name, me) in [
    ('talk', 'me_talk_ready'),
    ('vote', 'me_voting_unpicked'),
    ('given', 'me_voting_locked'),
  ]) {
    testWidgets('$name, ten friends: drawn and counted', (tester) async {
      standinPhone(tester, const Size(411, 915), 2);
      await _pump(tester, _ten(me));
      await loadStandin(tester);
      await saveStandin(tester, '$name-10-411x915');
      standinSay('$name draws', standinDrawn(tester));
      standinSay('$name tree', _tree(tester));
    });
    testWidgets('$name, ten friends, the smallest phone', (tester) async {
      standinPhone(tester, const Size(360, 560), 2);
      await _pump(tester, _ten(me));
      await loadStandin(tester);
      await saveStandin(tester, '$name-10-360x560');
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the talk to the vote: every frame counted', (tester) async {
    standinPhone(tester, const Size(411, 915), 2);
    final setup = await _pump(tester, _ten('me_talk_ready'));
    await loadStandin(tester);
    final built = <int>[];
    final painted = <int>[];
    debugOnRebuildDirtyWidget = (_, _) => built.last++;
    debugOnProfilePaint = (_) => painted.last++;
    setup
      ..answerMe(_ten('me_voting_unpicked'))
      ..resume();
    for (var i = 0; i < 200; i++) {
      built.add(0);
      painted.add(0);
      await tester.pump(const Duration(milliseconds: 16));
    }
    debugOnRebuildDirtyWidget = null;
    debugOnProfilePaint = null;
    expect(find.text(VoteCopy.pickName), findsWidgets);
    String sum(List<int> of) =>
        'most in a frame ${of.reduce(math.max)}, in all '
        '${of.reduce((a, b) => a + b)}, frames with any '
        '${of.where((n) => n > 0).length}';
    standinSay('change built', sum(built));
    standinSay('change painted', sum(painted));
  });

  test('the slices meet on whole device pixels at every size', () {
    for (var ratio = 1; ratio <= 3; ratio++) {
      for (var w = 360; w <= 411; w++) {
        for (var h = 560; h <= 915; h++) {
          final slices = StandinLayout(
            Size(w.toDouble(), h.toDouble()),
            ratio.toDouble(),
            others: const [],
            piles: const [],
          ).slices;
          double px(double v) => (v * ratio - (v * ratio).round()).abs();
          for (final (i, slice) in slices.indexed) {
            expect(px(slice.to.top), lessThan(1e-6), reason: '$w x $h @$ratio');
            expect(px(slice.to.bottom), lessThan(1e-6));
            expect(slice.to.left, 0);
            expect(slice.to.right, w);
            if (i > 0) expect(slice.to.top, slices[i - 1].to.bottom);
          }
          expect(slices.first.to.top, 0);
          expect(slices.last.to.bottom, h);
        }
      }
    }
  });

  if (!boardStandin) return;

  testWidgets('the board and every sign are the same through the change', (
    tester,
  ) async {
    standinPhone(tester, const Size(411, 915), 2);
    final setup = await _pump(tester, _ten('me_talk_ready'));
    await loadStandin(tester);
    final picture = find.descendant(
      of: find.byKey(const ValueKey('board')),
      matching: find.byType(CustomPaint),
    );
    final board = tester.state(find.byType(StandinBoard));
    final boardPaint = tester.renderObject(picture);
    final signs = tester.stateList(find.byType(StandinSign)).toList();
    final places = [
      for (final e in find.byType(StandinSign).evaluate())
        tester.getRect(find.byWidget(e.widget)),
    ];
    expect(signs, hasLength(9));

    final built = <String, int>{};
    var boardPainted = 0;
    debugOnRebuildDirtyWidget = (e, _) {
      final name = '${e.widget.runtimeType}';
      built[name] = (built[name] ?? 0) + 1;
    };
    debugOnProfilePaint = (o) {
      if (identical(o, boardPaint)) boardPainted++;
    };
    setup
      ..answerMe(_ten('me_voting_unpicked'))
      ..resume();
    for (var i = 0; i < 200; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(find.byType(StandinBoard), findsOneWidget);
    }
    debugOnRebuildDirtyWidget = null;
    debugOnProfilePaint = null;

    expect(find.text(VoteCopy.pickName), findsWidgets);
    expect(tester.state(find.byType(StandinBoard)), same(board));
    expect(tester.renderObject(picture), same(boardPaint));
    expect(tester.stateList(find.byType(StandinSign)).toList(), signs);
    expect([
      for (final e in find.byType(StandinSign).evaluate())
        tester.getRect(find.byWidget(e.widget)),
    ], places);
    expect(boardPainted, 0, reason: 'the picture is never painted again');
    standinSay('change, builds by widget', {
      for (final e
          in built.entries.toList()..sort((a, b) => b.value.compareTo(a.value)))
        if (e.key.startsWith('Standin') || e.value > 8) e.key: e.value,
    });
  });

  testWidgets('a tap picks and the rope runs; the button gives the vote', (
    tester,
  ) async {
    standinPhone(tester, const Size(411, 915), 2);
    final setup = await _pump(tester, _ten('me_voting_unpicked'));
    setup.answerPost('/vote/', 'game/vote_repicked');
    await loadStandin(tester);
    expect(find.byType(StandinRope), findsNothing);
    await pressLikeAFinger(tester, find.byKey(ValueKey(sheet.cleo.id)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    final rope = find.descendant(
      of: find.byType(StandinRope),
      matching: find.byType(CustomPaint),
    );
    final painted = <int>[];
    debugOnProfilePaint = (_) => painted.last++;
    for (var i = 0; i < 8; i++) {
      painted.add(0);
      await tester.pump(const Duration(milliseconds: 16));
    }
    debugOnProfilePaint = null;
    standinSay('render objects painted in each rope frame', painted);
    final canvas = TestRecordingCanvas();
    tester
        .widget<CustomPaint>(rope)
        .painter!
        .paint(canvas, const Size(411, 915));
    expect(canvas.invocations, hasLength(1));
    await saveStandin(tester, 'picking-10-411x915');
    await setup.settle(tester);
    await saveStandin(tester, 'picked-10-411x915');

    setup.answerPost('/vote/', 'game/vote_locked');
    await pressLikeAFinger(tester, find.byType(PrimaryButton).last);
    await setup.settle(tester);
    expect(
      tester.widget<PrimaryButton>(find.byType(PrimaryButton).last).phase,
      ButtonPhase.done,
    );
    await saveStandin(tester, 'locked-10-411x915');
  });

  testWidgets('My night held is on the board and tells the server', (
    tester,
  ) async {
    standinPhone(tester, const Size(411, 915), 2);
    final setup = await _pump(
      tester,
      sheet.tenLong(sheet.recordedMe('me_discussion_choose_seer')),
    );
    await loadStandin(tester);
    expect(find.byType(MyNightPanel), findsNothing);
    final held = await holdDown(tester, find.byType(NightNote));
    await setup.settle(tester);
    expect(find.byType(MyNightPanel), findsOneWidget);
    expect(setup.posts('/night-results/seen/'), 1);
    await loadStandin(tester);
    await saveStandin(tester, 'my-night-411x915');
    await held.up();
    await setup.settle(tester);
    expect(find.byType(MyNightPanel), findsNothing);
  });

  testWidgets('the vote called before its data is here: the board stays, no '
      'sign takes a tap', (tester) async {
    standinPhone(tester, const Size(411, 915), 2);
    final setup = await _pump(tester, _ten('me_talk_ready'));
    await loadStandin(tester);
    final board = tester.state(find.byType(StandinBoard));
    final signs = tester.stateList(find.byType(StandinSign)).toList();
    final reply = setup.http.hold(
      method: 'GET',
      path: '/onuw/games/${setup.gameId}/me/',
    );
    setup
      ..answerMe(_ten('me_voting_unpicked'))
      ..resume();
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(
      tester.widget<StandinBoard>(find.byType(StandinBoard)).phase,
      StandinPhase.vote,
    );
    expect(tester.state(find.byType(StandinBoard)), same(board));
    expect(tester.stateList(find.byType(StandinSign)).toList(), signs);
    expect(
      tester
          .widgetList<StandinSign>(find.byType(StandinSign))
          .every((sign) => sign.onTap == null),
      isTrue,
    );
    await saveStandin(tester, 'vote-loading-411x915');
    reply.release();
    await setup.settle(tester);
    expect(tester.state(find.byType(StandinBoard)), same(board));
    expect(tester.stateList(find.byType(StandinSign)).toList(), signs);
    expect(
      tester
          .widgetList<StandinSign>(find.byType(StandinSign))
          .every((sign) => sign.onTap != null),
      isTrue,
    );
  });

  for (final ratio in [1.0, 2.0, 3.0]) {
    testWidgets('no gap is drawn between the slices @$ratio', (tester) async {
      for (final size in const [
        Size(360, 560),
        Size(361, 641),
        Size(375, 667),
        Size(390, 844),
        Size(411, 915),
      ]) {
        standinPhone(tester, size, ratio);
        final slices = StandinLayout(
          size,
          ratio,
          others: const [],
          piles: const [],
        ).slices;
        final w = (size.width * ratio).round();
        final h = (size.height * ratio).round();
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder)..scale(ratio);
        for (final slice in slices) {
          canvas.drawRect(
            slice.to,
            Paint()
              ..isAntiAlias = false
              ..color = const Color(0xFFFFFFFF),
          );
        }
        final data = (await tester.runAsync(() async {
          final image = await recorder.endRecording().toImage(w, h);
          return image.toByteData();
        }))!;
        for (var i = 0; i < data.lengthInBytes; i += 4) {
          if (data.getUint32(i) != 0xFFFFFFFF) {
            fail('$size @$ratio: a hole at ${i ~/ 4 % w}, ${i ~/ 4 ~/ w}');
          }
        }
      }
    });
  }
}
