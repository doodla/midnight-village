// What a night leaves a player to read, every night and the longest names a
// table can give it, on the phones and text sizes it must fit whole, at 2x:
// My night held (08), and in `cards/` "You" held on the night board (06) once
// the turn is over.
// Run it with `just story-pictures`; it is not part of `just flutter-test`.
// `just contact-sheet <folder>` makes one sheet of each phone's folder.

import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/faces/night_report.dart';
import 'package:midnight_village/design_system/night/choose_prompt.dart';
import 'package:midnight_village/design_system/primitives/countdown.dart';
import 'package:midnight_village/design_system/primitives/face_down_card.dart';
import 'package:midnight_village/design_system/primitives/sealed_note.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/domain/game_me.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_screen.dart';

import '../test/helpers/contract/contract_shape.dart';
import '../test/helpers/component_sheet.dart' show holdDown, learnedOverrides;
import '../test/helpers/pump_skinned.dart';
import '../test/helpers/sheet/story_samples.dart';
import '../test/helpers/shell_setup.dart';

/// Where the pictures go: `--dart-define=STORY_PICTURES_DIR=/some/folder`.
const _dir = String.fromEnvironment(
  'STORY_PICTURES_DIR',
  defaultValue: 'build/story_pictures',
);
const _ratio = 2.0;
const _phones = <String, (Size, double)>{
  '411x844': (Size(411, 844), 1),
  '411x844-x1.6': (Size(411, 844), 1.6),
  '360x640': (Size(360, 640), 1),
  '360x640-x1.6': (Size(360, 640), 1.6),
  '360x560': (Size(360, 560), 1),
  '360x560-x2.0': (Size(360, 560), 2),
};

/// [night] with its team of [names]: off the contract in its values only.
Map<String, dynamic> _team(String night, List<String> names) {
  final me = allNights[night]!();
  for (final (i, name) in names.indexed) {
    ((me['players'] as List)[i + 1] as Map)['display_name'] = name;
  }
  final last = (me['night_results'] as List).last as Map;
  (last['revealed_info'] as Map)['teammate_names'] = names;
  checkHttpBody('GET', '/onuw/games/g/me/', 200, me);
  return me;
}

/// Every recorded night, then the worst: ten letters, twenty, many.
final _nights = <String, Map<String, dynamic> Function()>{
  ...allNights,
  'z-minion-three-of-ten': () =>
      _team('minion', ['Maximilian', 'Bernadette', 'Alessandra']),
  'z-minion-three-long': () => _team('minion', [
    'Bartholomew Jones',
    'Christopherina Woods',
    'Annabelle Whitlock',
  ]),
  'z-seer-long': () =>
      withLongNames(allNights['seer']!(), offContract: true).me,
  'z-robber-long': () =>
      withLongNames(allNights['robber']!(), offContract: true).me,
  'z-werewolf-four-partners': () => _team('werewolf-pair', [
    'Bartholomew Jones',
    'Christopherina Woods',
    'Annabelle Whitlock',
    'Maximilian',
  ]),
  for (final night in ['minion', 'robber', 'troublemaker', 'seer'])
    'z-doppelganger-$night-long': () => withLongNames(
      allNights['doppelganger-$night']!(),
      offContract: true,
    ).me,
};

Future<void> _save(WidgetTester tester, String folder, String name) async {
  await tester.runAsync(
    () => Future.wait([
      for (final e in find.byType(Image).evaluate())
        precacheImage((e.widget as Image).image, e),
    ]),
  );
  await tester.pump();
  await tester.pump(const Duration(seconds: 2));
  debugDisableShadows = false;
  final png = await tester.runAsync(() async {
    final image = await captureImage(tester.binding.rootElement!);
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return bytes!.buffer.asUint8List();
  });
  debugDisableShadows = true;
  Directory('$_dir/$folder').createSync(recursive: true);
  File('$_dir/$folder/$name.png').writeAsBytesSync(Uint8List.fromList(png!));
}

void main() {
  WidgetsApp.debugAllowBannerOverride = false;
  for (final MapEntry(key: folder, value: (size, scale)) in _phones.entries) {
    for (final MapEntry(key: name, value: body) in _nights.entries) {
      testWidgets('$name, $folder', (tester) async {
        tester.view.physicalSize = size * _ratio;
        tester.view.devicePixelRatio = _ratio;
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await pumpSkinned(
          tester,
          ProviderScope(
            overrides: learnedOverrides({...Cue.values}),
            child: TalkView(
              me: GameMe.fromJson(body()),
              clock: Countdown.held(192),
              onReady: () {},
            ),
          ),
        );
        await tester.pump();
        final finger = await holdDown(tester, find.byType(SealedNote));
        await _save(tester, folder, name);
        await finger.up();
      });
      testWidgets('$name, the card, $folder', (tester) async {
        tester.view.physicalSize = size * _ratio;
        tester.view.devicePixelRatio = _ratio;
        addTearDown(tester.view.reset);
        final me = turnOver(body());
        final setup = await ShellSetup.pump(
          tester,
          me,
          learned: const {Cue.hold},
          clock: DateTime.parse(
            me['deadline'] as String,
          ).subtract(const Duration(seconds: 14)),
          textScale: scale,
        );
        await setup.settle(tester);
        await holdDown(
          tester,
          find.ancestor(
            of: find.text(NightCopy.you),
            matching: find.byType(FaceDownCard),
          ),
        );
        await _save(tester, 'cards/$folder', name);
      });
      // A Doppelganger's card once the talk is on: whom she copied.
      if (NightReport.fromMe(body()).became) {
        testWidgets('$name, the card at the talk, $folder', (tester) async {
          tester.view.physicalSize = size * _ratio;
          tester.view.devicePixelRatio = _ratio;
          tester.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(tester.view.reset);
          addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
          final me = turnOver(body());
          await pumpSkinned(
            tester,
            Center(
              child: SizedBox(
                width: HeldFace.widthFor(size.width),
                child: HeldFace(
                  page: 0,
                  content: NightReport.fromMe(
                    me,
                  ).you(ChoosePrompt.fromMe(me), talk: true),
                ),
              ),
            ),
          );
          await _save(tester, 'cards/$folder', '$name-talk');
        });
      }
    }
  }
}
