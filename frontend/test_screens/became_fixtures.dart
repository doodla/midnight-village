import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/design_system/night/night_board.dart';
import 'package:midnight_village/design_system/primitives/face_down_card.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';

import '../test/helpers/component_sheet.dart' show holdDown;
import '../test/helpers/contract/contract_samples.dart';
import '../test/helpers/finger.dart';
import '../test/helpers/game_events.dart';
import '../test/helpers/sheet/became_samples.dart';
import '../test/helpers/sheet/sheet_data.dart' as sheet;
import '../test/helpers/shell_setup.dart';

// 06 on the Doppelganger's phone once her look is back (game 8's table,
// became_samples.dart), through the real shell.

/// The role she copied, up by itself as her look's answer brings it, over
/// the board (armed again when the copy acts at once).
Future<void> pumpBecame(WidgetTester tester, RoleId role) =>
    _looked(tester, _look, lookAnswered(role));

/// The same for a copied Minion on a night of [joinedNights].
Future<void> pumpBecameMinion(WidgetTester tester, String night) =>
    _looked(tester, _look, minionAnswered(night));

/// The role the server copied for her as her look ran out, up by itself as
/// window 2 brings it, with the team it wakes to.
Future<void> pumpBecameTimedOut(WidgetTester tester, RoleId role) async {
  final setup = await _shell(tester, _look);
  final me = herWindowTwo(role, HerTurn.lookTimedOut);
  setup
    ..answerMe(me)
    ..ws.addServerEvent(
      ContractSamples.map('ws/game/night_window_2_doppelganger'),
    )
    ..ws.addServerEvent(GameEvents.ownView(me));
  await setup.settle(tester);
  await tester.pump(const Duration(seconds: 3));
  await setup.settle(tester);
}

/// The same at ten with long names, hers copied from the longest.
Future<void> pumpBecameTenLong(WidgetTester tester, RoleId role) =>
    _looked(tester, _long(_look), _long(lookAnswered(role)));

/// "You" held in window 2, after all that night told her as [role].
Future<void> pumpBecameHeld(
  WidgetTester tester,
  RoleId role, {
  bool long = false,
}) async {
  final me = nightOver(role);
  await _shell(tester, long ? _long(me) : me);
  await holdDown(
    tester,
    find.ancestor(
      of: find.text(NightCopy.you),
      matching: find.byType(FaceDownCard),
    ),
  );
}

Map<String, dynamic> get _look =>
    sheet.recordedMe('me_choose_prompt_doppelganger_look');

Future<ShellSetup> _shell(
  WidgetTester tester,
  Map<String, dynamic> me, {
  Duration left = const Duration(seconds: 14),
}) async {
  final setup = await ShellSetup.pump(
    tester,
    me,
    learned: const {Cue.hold},
    // [left] before the deadline: a picture does not depend on the clock.
    clock: DateTime.parse(me['deadline'] as String).subtract(left),
  );
  await setup.settle(tester);
  return setup;
}

Future<void> _looked(
  WidgetTester tester,
  Map<String, dynamic> look,
  Map<String, dynamic> after,
) async {
  // A window with room to read in: in a short one her card stays down.
  final setup = await _shell(tester, roomToRead(look), left: herWindow);
  final board = tester.widget<NightBoard>(find.byType(NightBoard));
  final other = board.seats.firstWhere((s) => s.id != board.selfId);
  setup
    ..answerPost('/action/', 'game/choose_submitted_doppelganger_look')
    ..answerMe(roomToRead(after));
  // The card opening by itself is pictured at its moment, timed from the taps.
  const timed = 'the card opening by itself is pictured at its moment';
  await plainTap(tester, find.text(other.name).last, why: timed);
  await tester.pump();
  await plainTap(tester, find.byType(PrimaryButton).last, why: timed);
  await setup.settle(tester);
}

/// The longest names the server allows, on the players her night names.
final _names = {
  ...sheet.longNames,
  'Ben': 'Bartholomew Longname',
  'Dev': 'Philippa Ravenscroft',
  'Cleo': 'Rosalind Fairweather',
  'Hana': 'Jo',
};

/// [me] at a table of ten, everyone renamed, in what the night told too.
Map<String, dynamic> _long(Map<String, dynamic> me) {
  sheet.tableOf(me, add: 1, rename: _names);
  Object? renamed(Object? value) => switch (value) {
    final String name => _names[name] ?? name,
    final List<Object?> all => [for (final v in all) renamed(v)],
    _ => value,
  };
  for (final entry in (me['night_results'] as List).cast<Map>()) {
    final info = entry['revealed_info'] as Map;
    for (final key in info.keys.toList()) {
      info[key] = renamed(info[key]);
    }
  }
  return me;
}
