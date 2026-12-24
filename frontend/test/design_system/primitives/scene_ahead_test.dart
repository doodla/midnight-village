import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:midnight_village/design_system/feel/ambient.dart';
import 'package:midnight_village/design_system/feel/made_ahead.dart';
import 'package:midnight_village/design_system/feel/phase_change.dart';
import 'package:midnight_village/design_system/feel/stays.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/primitives/scene_switcher.dart';
import 'package:midnight_village/design_system/skin/skin_id.dart';
import 'package:midnight_village/design_system/skin/skin_theme.dart';

import '../../helpers/finger.dart';

class _Log {
  final made = <String, int>{};
  final drawn = <String, int>{};
  final laidOut = <String, int>{};
  final disposed = <String>[];
  final taps = <String>[];

  static void up(Map<String, int> count, String name) =>
      count.update(name, (n) => n + 1, ifAbsent: () => 1);
}

class _Ink extends SingleChildRenderObjectWidget {
  const _Ink(this.name, this.log);

  final String name;
  final _Log log;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderInk(name, log);
}

class _RenderInk extends RenderProxyBox {
  _RenderInk(this.name, this.log);

  final String name;
  final _Log log;

  @override
  void performLayout() {
    _Log.up(log.laidOut, name);
    size = constraints.biggest;
  }

  @override
  bool hitTestSelf(Offset position) => true;

  @override
  void paint(PaintingContext context, Offset offset) {
    _Log.up(log.drawn, name);
    context.canvas.drawRect(offset & size, Paint());
  }
}

class _Piece extends StatefulWidget {
  const _Piece(this.name, this.log);

  final String name;
  final _Log log;

  @override
  State<_Piece> createState() => _PieceState();
}

class _PieceState extends State<_Piece> {
  @override
  void initState() {
    super.initState();
    _Log.up(widget.log.made, widget.name);
  }

  @override
  void dispose() {
    widget.log.disposed.add(widget.name);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _Ink(widget.name, widget.log);
}

/// A board with a felt every screen has, and two cards of its own.
class _Board extends StatelessWidget {
  const _Board(this.name, this.log, {this.top = 100});

  final String name;
  final _Log log;
  final double top;

  @override
  Widget build(BuildContext context) => Stack(
    children: [
      Positioned(
        left: 0,
        right: 0,
        top: top,
        height: 400,
        child: ChangePart(
          name: ScreenPart.board,
          child: Stack(
            children: [
              Positioned.fill(
                child: Stays(name: #felt, child: _Piece('felt', log)),
              ),
              for (final i in [0, 1])
                Positioned(
                  left: 20,
                  width: 200,
                  top: 20 + 120.0 * i,
                  height: 100,
                  child: AheadPart(
                    child: ChangePart(
                      name: ScreenPart.row(i),
                      child: TextButton(
                        key: Key('$name-$i'),
                        onPressed: () => log.taps.add('$name-$i'),
                        child: SizedBox.expand(
                          child: Semantics(
                            label: '$name-$i',
                            child: _Piece('$name-$i', log),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    ],
  );
}

const _plain = PhaseChange('opens', beats: _beats, standing: _standing);

const _standing = PhaseChange(
  'opens',
  lasts: Duration(milliseconds: 1000),
  stands: [ScreenPart.board],
  beats: _beats,
);

const _beats = [
  Beat.leave(length: Motion.groundFade, parts: [ScreenPart.ground]),
  Beat.leave(
    length: Motion.fold,
    parts: [Marked()],
    stagger: Motion.foldStagger,
    move: PartMove.fold,
  ),
  Beat.land(
    at: Duration(milliseconds: 500),
    length: Motion.cardStand,
    parts: [Marked()],
    move: PartMove.fold,
  ),
];

Widget _app(
  String stage,
  Widget child, {
  SceneAhead<String>? ahead,
  bool carries = true,
  bool still = false,
  double text = 1,
  Locale language = const Locale('en'),
  PhaseChange change = _plain,
}) => MaterialApp(
  debugShowCheckedModeBanner: false,
  theme: skinTheme(SkinId.fallback.skin),
  builder: (context, app) => MediaQuery(
    data: MediaQuery.of(
      context,
    ).copyWith(disableAnimations: still, textScaler: TextScaler.linear(text)),
    child: Localizations.override(
      context: context,
      locale: language,
      child: app,
    ),
  ),
  home: Material(
    child: SceneSwitcher<String>(
      stage: stage,
      carries: carries,
      ahead: ahead,
      changeBetween: (from, to) => change,
      child: child,
    ),
  ),
);

/// Until everything named ahead is made: a step at a time.
Future<void> _quiet(WidgetTester tester, [int steps = 6]) async {
  for (var i = 0; i < steps; i++) {
    await tester.pump(QuietSteps.gap);
  }
}

void main() {
  late _Log log;
  setUp(() => log = _Log());

  Future<(Widget, SceneAhead<String>)> talkWithVoteAhead(
    WidgetTester tester, {
    double top = 100,
  }) async {
    final talk = _Board('talk', log);
    final ahead = SceneAhead(
      stage: 'vote',
      child: _Board('vote', log, top: top),
    );
    await tester.pumpWidget(_app('talk', talk));
    await tester.pumpWidget(_app('talk', talk, ahead: ahead));
    return (talk, ahead);
  }

  group('made ahead', () {
    testWidgets('is made a piece at a time, each in a frame of its own', (
      tester,
    ) async {
      await talkWithVoteAhead(tester);
      expect(log.made.containsKey('vote-0'), isFalse);
      final perFrame = <int>[];
      var before = log.made.length;
      for (var i = 0; i < 6; i++) {
        await tester.pump(QuietSteps.gap);
        perFrame.add(log.made.length - before);
        before = log.made.length;
      }
      expect(log.made['vote-0'], 1);
      expect(log.made['vote-1'], 1);
      expect(perFrame.every((made) => made <= 1), isTrue, reason: '$perFrame');
      expect(log.drawn['vote-0'], 1, reason: 'its drawing is ready');
      expect(log.made['felt'], 1, reason: 'the felt stays the shown one');
    });

    testWidgets('waits for a finger, and for whatever moves', (tester) async {
      final talk = _Board('talk', log);
      final ahead = SceneAhead(stage: 'vote', child: _Board('vote', log));
      await tester.pumpWidget(_app('talk', talk));
      final finger = await tester.startGesture(const Offset(400, 700));
      expect(FingerDown.instance.value, isTrue);
      await tester.pumpWidget(_app('talk', talk, ahead: ahead));
      await _quiet(tester, 20);
      expect(log.made.keys, isNot(contains('vote-0')));
      expect(find.byKey(const Key('vote-0')), findsNothing);
      await finger.up();
      await _quiet(tester, 20);
      expect(log.made['vote-0'], 1);
    });

    testWidgets('cannot be touched, heard, focused or found before its stage', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await talkWithVoteAhead(tester);
      await _quiet(tester);
      expect(find.bySemanticsLabel('talk-0'), findsOneWidget);
      expect(find.bySemanticsLabel('vote-0'), findsNothing);
      final vote = tester.element(find.byKey(const Key('vote-0')));
      expect(TickerMode.valuesOf(vote).enabled, isFalse);
      expect(AheadScope.of(vote), Presence.ahead);
      expect(Focus.of(vote).canRequestFocus, isFalse);
      await pressAtLikeAFinger(tester, const Offset(100, 170));
      expect(log.taps, ['talk-0']);
      expect(
        tester.hitTestOnBinding(const Offset(100, 170)).path.where((entry) {
          final target = entry.target;
          return target is _RenderInk && target.name.startsWith('vote');
        }),
        isEmpty,
      );
      semantics.dispose();
    });

    testWidgets('is one screen, updated or thrown away', (tester) async {
      final (talk, ahead) = await talkWithVoteAhead(tester);
      await _quiet(tester);
      await tester.pumpWidget(
        _app(
          'talk',
          talk,
          ahead: SceneAhead(stage: 'vote', child: _Board('vote', log, top: 90)),
        ),
      );
      await _quiet(tester);
      expect(log.made['vote-0'], 1, reason: 'the same stage: brought to date');

      await tester.pumpWidget(_app('talk', talk, ahead: ahead, text: 1.5));
      expect(find.byKey(const Key('vote-0')), findsNothing);
      await _quiet(tester);
      expect(log.made['vote-0'], 2, reason: 'another text size: made anew');

      const other = Locale('de');
      await tester.pumpWidget(
        _app('talk', talk, ahead: ahead, text: 1.5, language: other),
      );
      expect(find.byKey(const Key('vote-0')), findsNothing);
      await _quiet(tester);
      expect(log.made['vote-0'], 3, reason: 'another language: made anew');

      await tester.pumpWidget(
        _app(
          'talk',
          talk,
          text: 1.5,
          ahead: SceneAhead(stage: 'end', child: _Board('end', log)),
        ),
      );
      await _quiet(tester);
      expect(find.byKey(const Key('vote-0')), findsNothing);
      expect(find.byKey(const Key('end-0')), findsOneWidget);

      await tester.pumpWidget(_app('talk', talk, text: 1.5));
      expect(find.byKey(const Key('end-0')), findsNothing);
      expect(log.disposed.where((name) => name == 'end-0'), hasLength(1));
      await tester.pump(const Duration(seconds: 1));
    });
  });

  group('a change to a screen made ahead', () {
    testWidgets('stands the board: it is neither made nor drawn again', (
      tester,
    ) async {
      final (_, ahead) = await talkWithVoteAhead(tester);
      await _quiet(tester);
      final (made, drawn, laidOut) = (
        {...log.made},
        {...log.drawn},
        {...log.laidOut},
      );
      await tester.pumpWidget(_app('vote', ahead.child));
      for (var ms = 0; ms < 1300; ms += 16) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(log.made, made, reason: 'nothing is built at the change');
      expect(log.drawn, drawn, reason: 'nothing is drawn again');
      expect(log.laidOut, laidOut, reason: 'nothing is laid out again');
      expect(log.disposed, unorderedEquals(['talk-0', 'talk-1']));
      await pressLikeAFinger(tester, find.byKey(const Key('vote-0')));
      expect(log.taps, ['vote-0']);
    });

    testWidgets('lets the leaver go as soon as it lies flat', (tester) async {
      final (_, ahead) = await talkWithVoteAhead(tester);
      await _quiet(tester);
      await tester.pumpWidget(_app('vote', ahead.child));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(log.disposed, isEmpty);
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 16));
      expect(log.disposed, unorderedEquals(['talk-0', 'talk-1']));
      expect(log.made['felt'], 1);
      expect(tester.hasRunningAnimations, isTrue);
      await tester.pumpAndSettle();
    });

    testWidgets('takes a touch on a row from its first frame', (tester) async {
      final (_, ahead) = await talkWithVoteAhead(tester);
      await _quiet(tester);
      await tester.pumpWidget(_app('vote', ahead.child));
      await pressAtLikeAFinger(tester, const Offset(100, 170));
      expect(log.taps, ['vote-0']);
      await tester.pumpAndSettle();
      expect(log.made['felt'], 1);
    });

    testWidgets('hands the felt on over change after change', (tester) async {
      final (_, ahead) = await talkWithVoteAhead(tester);
      await _quiet(tester);
      final end = SceneAhead(stage: 'end', child: _Board('end', log));
      await tester.pumpWidget(_app('vote', ahead.child, ahead: end));
      await tester.pumpAndSettle();
      await _quiet(tester);
      await tester.pumpWidget(_app('end', end.child));
      await tester.pumpAndSettle();
      expect(log.made['felt'], 1);
      expect(log.drawn['felt'], 1);
      expect(find.byKey(const Key('vote-0')), findsNothing);
    });

    testWidgets('plays as it is without it when it was not made in time', (
      tester,
    ) async {
      final (_, ahead) = await talkWithVoteAhead(tester);
      await tester.pumpWidget(_app('vote', ahead.child));
      expect(find.byKey(const Key('vote-0')), findsOneWidget);
      await pressAtLikeAFinger(tester, const Offset(100, 170));
      expect(log.taps, ['vote-0'], reason: 'no wait for what was not made');
      await tester.pumpAndSettle();
      expect(log.made['felt'], 2);
    });

    testWidgets('plays as it is where the board is in another place', (
      tester,
    ) async {
      final (_, ahead) = await talkWithVoteAhead(tester, top: 140);
      await _quiet(tester);
      await tester.pumpWidget(_app('vote', ahead.child));
      await tester.pumpAndSettle();
      expect(log.made['felt'], 2);
      expect(log.made['vote-0'], 1, reason: 'the screen made is still used');
    });

    testWidgets('is a cut with reduce motion', (tester) async {
      final talk = _Board('talk', log);
      final ahead = SceneAhead(stage: 'vote', child: _Board('vote', log));
      await tester.pumpWidget(_app('talk', talk, ahead: ahead, still: true));
      await _quiet(tester);
      await tester.pumpWidget(_app('vote', ahead.child, still: true));
      expect(tester.hasRunningAnimations, isFalse);
      expect(find.byKey(const Key('talk-0')), findsNothing);
      expect(log.made['vote-0'], 1);
      expect(log.made['felt'], 1);
    });
  });

  testWidgets('a change that fades in place of folding hands the felt on '
      'too, and lets the leaver go', (tester) async {
    const fades = PhaseChange(
      'opens',
      lasts: Duration(milliseconds: 1000),
      stands: [ScreenPart.ground, ScreenPart.board],
      beats: [
        Beat.leave(length: Motion.fold, parts: [Marked()]),
        Beat.land(length: Motion.cardStand, parts: [Marked()]),
      ],
    );
    const change = PhaseChange('opens', beats: _beats, standing: fades);
    final talk = _Board('talk', log);
    final ahead = SceneAhead(stage: 'vote', child: _Board('vote', log));
    await tester.pumpWidget(_app('talk', talk, ahead: ahead, change: change));
    await _quiet(tester);
    await tester.pumpWidget(_app('vote', ahead.child, change: change));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 16));
    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('talk-0')), findsNothing);
    expect(log.made['felt'], 1);
    await tester.pumpAndSettle();
    expect(log.drawn['felt'], 1);
  });

  testWidgets('a switcher that carries nothing draws each screen its own', (
    tester,
  ) async {
    await tester.pumpWidget(_app('talk', _Board('talk', log), carries: false));
    await tester.pumpWidget(_app('vote', _Board('vote', log), carries: false));
    await tester.pumpAndSettle();
    expect(log.made['felt'], 2);
  });
}
