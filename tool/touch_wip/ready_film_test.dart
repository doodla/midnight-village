import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/primitives/sound_board.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_screen.dart';

import '../test/helpers/art_decoded.dart';
import '../test/helpers/contract/contract_samples.dart';
import '../test/helpers/mock_http_client.dart';
import '../test/helpers/sent_screens.dart';
import '../test/helpers/shell_setup.dart';

const _dir = String.fromEnvironment('OUT');
const _step = Duration(microseconds: 16667);

class _Film {
  _Film(this.name) {
    Directory('$_dir/$name').createSync(recursive: true);
  }
  final String name;
  var n = 0;
  Future<void> frame(WidgetTester tester) async {
    final png = await tester.runAsync(() async {
      final image = await captureImage(tester.binding.rootElement!);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      return bytes!.buffer.asUint8List();
    });
    File(
      '$_dir/$name/${(n++).toString().padLeft(3, '0')}.png',
    ).writeAsBytesSync(png!);
  }

  Future<void> run(WidgetTester tester, int frames) async {
    for (var i = 0; i < frames; i++) {
      await tester.pump(_step);
      await frame(tester);
    }
  }

  Future<void> tap(WidgetTester tester, Offset at) async {
    final f = await tester.startGesture(at);
    await run(tester, 5);
    await f.up();
  }
}

Future<ShellSetup> _open(
  WidgetTester tester,
  Map<String, dynamic> me, {
  Size size = const Size(411, 823),
  Future<void> Function(WidgetTester)? reach,
  bool night = false,
}) async {
  tester.view.physicalSize = size * 2;
  tester.view.devicePixelRatio = 2;
  addTearDown(tester.view.reset);
  debugDisableShadows = false;
  final s = await ShellSetup.pump(
    tester,
    me,
    learned: Cue.values.toSet(),
    before: night ? (s) => s.answerNightResultsSeen() : null,
  );
  await s.settle(tester);
  if (reach != null) await reach(tester);
  await loadPictures(tester);
  await tester.pump(const Duration(seconds: 1));
  return s;
}

Offset _button(WidgetTester t) =>
    t.getCenter(find.byType(PrimaryButton).last);

Future<void> _end(WidgetTester t, ShellSetup s) async {
  debugDisableShadows = true;
  await s.settle(t);
  await s.close(t);
}

/// One tap on Ready, the server's answer [wait] frames after it.
Future<void> _press(
  WidgetTester t,
  ShellSetup s,
  _Film film,
  String answer,
  int after,
) async {
  final held = s.http.hold(
    method: 'POST',
    path: '/onuw/games/${s.gameId}/ready/',
  );
  if (answer.endsWith('_off')) {
    // The recorded answer is Ben's, taken while Ana stays ready; here Ana
    // takes her own back, so nobody is left.
    final body = {...ContractSamples.map('http/$answer')};
    body['progress'] = {
      ...body['progress'] as Map<String, dynamic>,
      'done': 0,
      'pending': [27, 28, 29, 30, 31],
    };
    s.http.answer('POST', '/onuw/games/${s.gameId}/ready/', body);
  } else {
    s.answerPost('/ready/', answer);
  }
  await film.tap(t, _button(t));
  await film.run(t, 4);
  held.releaseAll();
  await film.run(t, after);
}

void main() {
  for (final (name, size) in [
    ('talk', const Size(411, 823)),
    ('talk_small', const Size(360, 640)),
  ]) {
    testWidgets(name, (t) async {
      final s = await _open(
        t,
        recordedMe('me_discussion_choose_seer'),
        size: size,
      );
      final film = _Film(name);
      await film.run(t, 15);
      await _press(t, s, film, 'game/ready_talk', 75);
      await _press(t, s, film, 'game/ready_talk_off', 45);
      await _end(t, s);
    });
  }

  testWidgets('lost', (t) async {
    final s = await _open(t, recordedMe('me_talk_ready'));
    final film = _Film('lost');
    await film.run(t, 15);
    s.failPost('/ready/');
    await film.tap(t, _button(t));
    await film.run(t, 20);
    for (
      var i = 0;
      i < 900 && find.text(BannerCopy.tryAgain).evaluate().isEmpty;
      i++
    ) {
      await t.pump(_step);
    }
    await film.run(t, 60);
    await _end(t, s);
  });

  testWidgets('look', (t) async {
    final s = await _open(
      t,
      recordedMe('me_look_stage'),
      reach: sentScreens.first.reach,
    );
    final film = _Film('look');
    await film.run(t, 15);
    await _press(t, s, film, 'game/ready_look', 90);
    await _end(t, s);
  });

  for (final (name, size) in [
    ('horn', const Size(411, 823)),
    ('horn_small', const Size(360, 640)),
  ]) {
    testWidgets(name, (t) async {
      final s = await _open(
        t,
        recordedMe('me_discussion_choose_seer'),
        size: size,
      );
      final horn = t.getRect(find.byType(SoundHorn));
      final ready = t.getRect(find.byType(PrimaryButton).last);
      // ignore: avoid_print
      print('RECT $name horn $horn ready $ready gap ${horn.left - ready.right}');
      s.answerPost('/ready/', 'game/ready_talk');
      for (var x = ready.right - 12; x <= horn.right + 4; x += 4) {
        final hit = HitTestResult();
        t.binding.hitTestInView(hit, Offset(x, horn.center.dy), t.view.viewId);
        bool on(Finder f) => hit.path.any(
          (e) => e.target == t.renderObject(f) ,
        );
        // ignore: avoid_print
        print('HIT $name $x ready ${on(find.byType(PrimaryButton).last)} horn ${on(find.byType(SoundHorn))}');
      }
      final film = _Film(name);
      await film.run(t, 10);
      // The finger goes for the horn and lands on Ready's edge.
      await film.tap(t, Offset(ready.right - 6, horn.center.dy));
      await film.run(t, 60);
      await _end(t, s);
    });
  }

  // A thumb on its way to the night's button when the morning comes: it
  // lands on Ready 1.2 s after (counted at the played tables), and is taken
  // back once the phone has said so.
  testWidgets('slip', (t) async {
    final s = await _open(
      t,
      recordedMe('me_choose_prompt_seer'),
      reach: sentScreens[1].reach,
      night: true,
    );
    final film = _Film('slip');
    await film.run(t, 30);
    s
      ..answerMe(recordedMe('me_discussion_choose_seer'))
      ..resume();
    for (var i = 0; i < 60 && find.byType(TalkScreen).evaluate().isEmpty; i++) {
      await film.run(t, 1);
    }
    expect(find.byType(TalkScreen), findsOneWidget);
    await film.run(t, 72);
    await _press(t, s, film, 'game/ready_talk', 90);
    expect(s.posts('/ready/'), 1);
    await _press(t, s, film, 'game/ready_talk_off', 45);
    expect(s.posts('/ready/'), 2);
    await _end(t, s);
  });
}
