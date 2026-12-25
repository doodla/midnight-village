// A part of the arriving screen whose data lands while the change plays, laid
// out where nothing above it is laid out again (a tight box): never drawn
// whole for a frame before it stands up (`RenderPartedScreen`), in a change of
// its own and in the table's.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/feel/phase_change.dart';
import 'package:midnight_village/design_system/primitives/scene_switcher.dart';
import 'package:midnight_village/features/game/presentation/shell/table_changes.dart';

const _ms = Duration(milliseconds: 1);

const _folds = PhaseChange(
  'folds',
  lasts: Duration(milliseconds: 400),
  stays: ['stays'],
  beats: [
    Beat.leave(length: Duration(milliseconds: 100), parts: [Marked()]),
    Beat.land(
      at: Duration(milliseconds: 200),
      length: Duration(milliseconds: 100),
      parts: [Marked()],
      move: PartMove.fold,
    ),
  ],
);

class _Ink extends CustomPainter {
  const _Ink(this.onPaint);

  final VoidCallback onPaint;

  @override
  void paint(Canvas canvas, Size size) => onPaint();

  @override
  bool shouldRepaint(_Ink old) => false;
}

/// How often each part was drawn, once [landed] brings them.
class _Table {
  _Table([this.change = _folds]);

  final PhaseChange change;
  final landed = ValueNotifier(false);
  final drawn = <Object, int>{ScreenPart.header: 0, 'stays': 0};

  Widget app(String stage) => Directionality(
    textDirection: TextDirection.ltr,
    child: MediaQuery(
      data: const MediaQueryData(size: Size(800, 600)),
      child: SceneSwitcher<String>(
        stage: stage,
        changeBetween: (_, _) => change,
        child: stage == 'end'
            ? const SizedBox.expand()
            : Center(
                child: SizedBox(
                  width: 300,
                  height: 300,
                  child: ValueListenableBuilder(
                    valueListenable: landed,
                    builder: (context, here, _) => Column(
                      children: [
                        if (here)
                          for (final name in drawn.keys)
                            Expanded(
                              child: ChangePart(
                                name: name,
                                child: CustomPaint(
                                  size: Size.infinite,
                                  painter: _Ink(
                                    () => drawn[name] = drawn[name]! + 1,
                                  ),
                                ),
                              ),
                            ),
                      ],
                    ),
                  ),
                ),
              ),
      ),
    ),
  );

  /// The change from the end [at] in, its data landing on that frame.
  Future<void> lands(WidgetTester tester, Duration at) async {
    addTearDown(landed.dispose);
    await tester.pumpWidget(app('end'));
    await tester.pumpWidget(app('table'));
    await tester.pump(at - _ms);
    landed.value = true;
    await tester.pump(_ms);
  }
}

void main() {
  for (final change in [
    TableChanges.nightfall,
    TableChanges.dawn,
    TableChanges.voteOpens,
    TableChanges.playAgain,
  ]) {
    testWidgets(
      '${change.name}: a part that lands early is not drawn until its '
      'beat',
      (tester) async {
        // Without its sky: the parts alone.
        final table = _Table(
          PhaseChange(change.name, lasts: change.lasts, beats: change.beats),
        );
        await table.lands(tester, _ms * 50);
        expect(table.drawn[ScreenPart.header], 0);
        await tester.pumpAndSettle();
        expect(table.drawn[ScreenPart.header], greaterThan(0));
      },
    );
  }

  testWidgets('with no change running, what lands is drawn at once, and once', (
    tester,
  ) async {
    final table = _Table();
    addTearDown(table.landed.dispose);
    await tester.pumpWidget(table.app('table'));
    table.landed.value = true;
    await tester.pump();
    expect(table.drawn.values, [1, 1]);
    await tester.pumpAndSettle();
    expect(table.drawn.values, [1, 1]);
  });

  testWidgets('a part that lands before its beat is not drawn until it stands '
      'up, and then it is', (tester) async {
    final table = _Table();
    await table.lands(tester, _ms * 50);
    expect(table.drawn[ScreenPart.header], 0);
    await tester.pump(_ms * 16);
    expect(table.drawn[ScreenPart.header], 0);
    await tester.pump(_ms * 184);
    expect(table.drawn[ScreenPart.header], 1);
    await tester.pumpAndSettle();
    expect(table.drawn[ScreenPart.header], 1);
  });

  testWidgets('a part that lands in the middle of its beat, in place of its '
      'wait, is there on that frame, on its way up', (tester) async {
    var drawn = 0;
    Widget app(String stage, {bool held = false}) => Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: const MediaQueryData(size: Size(800, 600)),
        child: SceneSwitcher<String>(
          stage: stage,
          held: held,
          landed: (change, _) => change,
          changeBetween: (_, _) => _folds,
          child: stage == 'end'
              ? const SizedBox.expand()
              : Center(
                  child: SizedBox(
                    width: 300,
                    height: 300,
                    child: ChangePart(
                      key: ValueKey(held),
                      name: ScreenPart.board,
                      child: CustomPaint(
                        size: Size.infinite,
                        painter: _Ink(() => held ? null : drawn++),
                      ),
                    ),
                  ),
                ),
        ),
      ),
    );
    await tester.pumpWidget(app('end'));
    await tester.pumpWidget(app('table', held: true));
    await tester.pump(_ms * 250);
    await tester.pumpWidget(app('table'), duration: _ms * 16);
    expect(drawn, 1);
    final screen = tester.allRenderObjects.whereType<RenderPartedScreen>().last;
    expect(
      screen.lookAt(const Offset(400, 300)).height,
      inExclusiveRange(0, 1),
    );
    await tester.pumpAndSettle();
  });

  testWidgets('a part that lands while nothing moves, beside a button whose '
      'words were drawn before, waits for its beat too', (tester) async {
    final landed = ValueNotifier(false);
    addTearDown(landed.dispose);
    var drawn = 0;
    Widget app(String stage) => Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: const MediaQueryData(size: Size(800, 600)),
        child: SceneSwitcher<String>(
          stage: stage,
          changeBetween: (_, _) => _folds,
          child: stage == 'end'
              ? const SizedBox.expand()
              : Column(
                  children: [
                    const ChangePart(
                      name: 'stays',
                      child: ChangePart(
                        name: ScreenPart.words,
                        child: SizedBox(width: 300, height: 50),
                      ),
                    ),
                    SizedBox(
                      width: 300,
                      height: 300,
                      child: ValueListenableBuilder(
                        valueListenable: landed,
                        builder: (context, here, _) => here
                            ? ChangePart(
                                name: ScreenPart.header,
                                child: CustomPaint(
                                  size: Size.infinite,
                                  painter: _Ink(() => drawn++),
                                ),
                              )
                            : const SizedBox.expand(),
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
    await tester.pumpWidget(app('end'));
    await tester.pumpWidget(app('table'));
    await tester.pump(_ms * 120);
    await tester.pump(_ms * 20);
    landed.value = true;
    await tester.pump(_ms * 20);
    expect(drawn, 0);
    await tester.pump(_ms * 90);
    expect(drawn, isPositive);
    await tester.pumpAndSettle();
  });

  testWidgets('a part the change stays on is there on the frame it lands', (
    tester,
  ) async {
    final table = _Table();
    await table.lands(tester, _ms * 50);
    await tester.pump(_ms * 16);
    expect(table.drawn['stays'], greaterThan(0));
    await tester.pumpAndSettle();
  });

  testWidgets('a part that lands on the last frames of a change is there once '
      'it is over', (tester) async {
    final table = _Table();
    await table.lands(tester, _ms * 399);
    await tester.pumpAndSettle();
    expect(table.drawn[ScreenPart.header], greaterThan(0));
  });
}
