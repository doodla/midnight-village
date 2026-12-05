// The waiting lantern in motion: let down and lit, out with "Try again",
// relit and drawn up, every busy control lit (in both dresses), and 09
// losing the server and getting it back (the screen's own lantern), one PNG per
// 34 ms into a folder, for a recording. Run it with
// `../tool/heavy.py -- flutter test test_screens/lantern_frames_test.dart --dart-define=ENV=dev`;
// it is not part of `just flutter-test`.
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/primitives/hanging_lantern.dart';
import 'package:midnight_village/design_system/primitives/notice.dart';
import 'package:midnight_village/design_system/primitives/paper_scrap.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/primitives/secondary_button.dart';
import 'package:midnight_village/design_system/primitives/text_action.dart';
import 'package:midnight_village/design_system/primitives/waiting_sign.dart';
import 'package:midnight_village/design_system/skin/dress.dart';
import 'package:midnight_village/design_system/skin/ground.dart';
import 'package:midnight_village/design_system/skin/ground_scope.dart';
import 'package:midnight_village/design_system/skin/skin.dart';
import 'package:midnight_village/design_system/skin/skin_id.dart';
import 'package:midnight_village/design_system/skin/skin_theme.dart';

import '../test/helpers/sheet/sheet_data.dart' as sheet;
import 'shell_fixtures.dart';

const _dir = String.fromEnvironment(
  'LANTERN_FRAMES_DIR',
  defaultValue: 'build/lantern_frames',
);

const _step = Duration(milliseconds: 34);

const _width = 390.0;
const _height = 440.0;
const _ratio = 2.0;

class _Stage {
  final failing = ValueNotifier(false);
  final lost = ValueNotifier(false);
  final busy = ValueNotifier(false);
  final waiting = ValueNotifier(false);
}

class _StageView extends StatelessWidget {
  const _StageView(this.stage);

  final _Stage stage;

  @override
  Widget build(BuildContext context) {
    final band = ColoredBox(
      color: context.ground.panel,
      child: const SizedBox(height: Space.xxl, width: double.infinity),
    );
    return ListenableBuilder(
      listenable: Listenable.merge([
        stage.failing,
        stage.lost,
        stage.busy,
        stage.waiting,
      ]),
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LanternEdge(child: band),
          SizedBox(
            height: 110,
            child: stage.waiting.value
                ? Waiting(
                    failing: stage.failing.value,
                    onRetry: () {},
                    centred: true,
                  )
                : const SizedBox.shrink(),
          ),
          LanternEdge(child: band),
          SizedBox(
            height: 110,
            child: Center(
              child: stage.lost.value
                  ? LostSign(spoken: BannerCopy.notSent, onRetry: () {})
                  : const SizedBox.shrink(),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(Space.lg),
            child: PrimaryButton(
              label: TableCopy.start,
              busy: stage.busy.value,
              onPressed: () {},
            ),
          ),
        ],
      ),
    );
  }
}

class _ButtonsView extends StatelessWidget {
  const _ButtonsView(this.stage);

  final _Stage stage;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: stage.busy,
    builder: (context, busy, _) => Padding(
      padding: const EdgeInsets.all(Space.lg),
      child: Column(
        spacing: Space.lg,
        children: [
          PrimaryButton(label: TableCopy.start, busy: busy, onPressed: () {}),
          SecondaryButton(
            label: EndCopy.playAgain,
            busy: busy,
            onPressed: () {},
          ),
          PaperScrap(
            label: BannerCopy.tryAgain,
            sends: true,
            busy: busy,
            onTap: () {},
          ),
          TextAction(label: CommonCopy.leave, busy: busy, onPressed: () {}),
        ],
      ),
    ),
  );
}

class _Film {
  _Film(this.name) {
    final folder = Directory('$_dir/$name');
    if (folder.existsSync()) folder.deleteSync(recursive: true);
    folder.createSync(recursive: true);
  }

  final String name;
  var _n = 0;
  var _at = Duration.zero;

  Future<void> frame(WidgetTester tester, String note) async {
    final png = await tester.runAsync(() async {
      final image = await captureImage(tester.binding.rootElement!);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      return bytes!.buffer.asUint8List();
    });
    File(
      '$_dir/$name/${(_n++).toString().padLeft(3, '0')}'
      '-${_at.inMilliseconds}ms-$note.png',
    ).writeAsBytesSync(Uint8List.fromList(png!));
  }

  Future<void> run(WidgetTester tester, Duration span, String note) async {
    for (var t = Duration.zero; t < span; t += _step) {
      await tester.pump(_step);
      _at += _step;
      await frame(tester, note);
    }
  }
}

Future<_Stage> _pump(
  WidgetTester tester, {
  bool still = false,
  bool buttons = false,
  Dress dress = Dress.paper,
}) async {
  tester.view.physicalSize = const Size(_width * _ratio, _height * _ratio);
  tester.view.devicePixelRatio = _ratio;
  addTearDown(tester.view.reset);
  final stage = _Stage();
  await tester.pumpWidget(
    MediaQuery(
      data: MediaQueryData(
        size: const Size(_width, _height),
        devicePixelRatio: _ratio,
        disableAnimations: still,
      ),
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: skinTheme(SkinId.fallback.skin),
        builder: (context, app) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: still),
          child: GroundScope(ground: GroundKind.night, child: app!),
        ),
        home: Scaffold(
          body: GroundScope(
            ground: GroundKind.night,
            fill: true,
            child: DressScope(
              dress: dress,
              child: buttons ? _ButtonsView(stage) : _StageView(stage),
            ),
          ),
        ),
      ),
    ),
  );
  return stage;
}

Future<void> _wait(
  WidgetTester tester,
  String name, {
  bool still = false,
}) async {
  final s = await _pump(tester, still: still);
  final film = _Film(name);
  await film.frame(tester, 'before');
  s.waiting.value = true;
  await film.run(tester, const Duration(milliseconds: 1800), 'waiting');
  s.failing.value = true;
  await film.run(tester, const Duration(milliseconds: 2000), 'out');
  s.failing.value = false;
  await film.run(tester, const Duration(milliseconds: 1200), 'relit');
  s.waiting.value = false;
  await film.run(tester, const Duration(milliseconds: 200), 'answered');
}

Future<void> _lost(
  WidgetTester tester,
  String name, {
  bool still = false,
}) async {
  final s = await _pump(tester, still: still);
  final film = _Film(name);
  await film.frame(tester, 'before');
  s.lost.value = true;
  await film.run(tester, const Duration(milliseconds: 2400), 'lost');
  s.lost.value = false;
  await film.run(tester, const Duration(milliseconds: 1400), 'back');
}

void main() {
  testWidgets('wait: let down lit, out with Try again, relit', (tester) async {
    await _wait(tester, 'wait');
  });

  testWidgets('lost: out beside "Try again", then gone', (tester) async {
    await _lost(tester, 'lost');
  });

  for (final (name, dress) in [
    ('button', Dress.paper),
    ('button-plain', Dress.plain),
  ]) {
    testWidgets('$name: pressed in and lit while its tap is on its way, '
        'light words lit at their edge', (tester) async {
      final s = await _pump(tester, buttons: true, dress: dress);
      final film = _Film(name);
      await film.frame(tester, 'rest');
      s.busy.value = true;
      await film.run(tester, const Duration(milliseconds: 2400), 'busy');
      s.busy.value = false;
      await film.run(tester, const Duration(milliseconds: 300), 'done');
    });
  }

  testWidgets('reduce motion: the wait and the lost sign hang still', (
    tester,
  ) async {
    await _wait(tester, 'wait-still', still: true);
  });

  testWidgets('reduce motion: lost', (tester) async {
    await _lost(tester, 'lost-still', still: true);
  });

  testWidgets('09 offline: the connection drops, then heals', (tester) async {
    final setup = await pumpVoteOpen(tester);
    final film = _Film('offline-09');
    await film.frame(tester, 'before');
    setup
      ..socket(connected: false)
      ..failMe()
      ..resume();
    await film.run(tester, const Duration(milliseconds: 2400), 'offline');
    setup
      ..answerMe(sheet.recordedMe('me_voting_unpicked'))
      ..socket(connected: true)
      ..resume();
    await film.run(tester, const Duration(milliseconds: 1400), 'back');
  });
}
