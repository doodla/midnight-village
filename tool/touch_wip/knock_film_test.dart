import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/design_system/primitives/name_tag.dart';

import '../test/helpers/art_decoded.dart';
import '../test/helpers/contract/server_json.dart' show withValues;
import '../test/helpers/sheet/sheet_data.dart' as sheet;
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

Future<void> _end(WidgetTester t, ShellSetup s) async {
  debugDisableShadows = true;
  await s.settle(t);
  await s.close(t);
}


Map<String, dynamic> _me(int me, int last, {required bool vote, bool open = false}) {
  final talk = sheet.recordedMe('me_talk_ready');
  final seats = [
    for (final p in talk['players'] as List) (p as Map)['player_id'] as int,
  ];
  final mine = me != last;
  return withValues(talk, {
    'player_id': me,
    'ready': vote ? null : mine,
    'progress': {
      'stage': vote ? 'vote' : 'talk',
      'done': 4,
      'needed': 5,
      'pending': [last],
      'gone': <int>[],
    },
    if (vote) ...{
      'phase': 'voting',
      'stage': 'vote.000000000004',
      'vote_targets': seats.where((s) => s != me).toList(),
      'my_vote': open ? null : {'target_player_id': 28, 'locked': mine},
    },
  });
}

void main() {
  testWidgets('voteopen_b', (t) async {
    final s = await _open(t, _me(31, 31, vote: true, open: true));
    final film = _Film('voteopen_b');
    await film.run(t, 31);
    s.ws.addOffContractEvent({'type': 'knock', 'player_id': 31});
    await film.run(t, 60);
    await _end(t, s);
  });
  for (final vote in [false, true]) {
    for (final (tail, size) in [
      ('', const Size(411, 823)),
      ('_small', const Size(360, 640)),
    ]) {
      for (final knocks in [true, false]) {
        final name =
            '${vote ? 'vote' : 'talk'}$tail${knocks ? '_a' : '_b'}';
        testWidgets(name, (t) async {
          final s = await _open(
            t,
            _me(knocks ? 27 : 31, 31, vote: vote),
            size: size,
          );
          final film = _Film(name);
          await film.run(t, 20);
          if (knocks) {
            s.failPost('/knock/');
            await film.tap(
              t,
              t.getCenter(
                find.byWidgetPredicate((w) => w is NameTag && w.name == 'Esme'),
              ),
            );
          } else {
            await film.run(t, 5);
          }
          await film.run(t, 6);
          s.ws.addOffContractEvent({'type': 'knock', 'player_id': 31});
          await film.run(t, 60);
          await _end(t, s);
        });
      }
    }
  }
}
