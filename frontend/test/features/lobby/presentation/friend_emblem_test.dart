// A friend who joins 02 has their emblem in the frame their name first
// appears in: every emblem the server can still hand out is decoded while
// the table is up (`ArtAhead.table`), at the size a row draws it.

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/primitives/player_row.dart';

import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/contract/server_json.dart' show withValues;
import '../../../helpers/real_wait.dart';
import '../../../helpers/table_setup.dart';

/// Ana's recorded table of nine and the tenth friend, Jon, with the one
/// emblem left; the first [seated] of them.
Map<String, dynamic> _table(int seated) {
  final table = v2Lobby('detail_auto_deck_9');
  final nine = (table['players'] as List).cast<Map<String, dynamic>>();
  final jon = withValues(nine.last, {
    'user': withValues(nine.last['user'] as Map<String, dynamic>, {
      'id': 55,
      'display_name': 'Jon',
    }),
    'token': 'thorn',
  });
  return withValues(table, {
    'players': [...nine, jon].take(seated).toList(),
  });
}

/// The table is up and nothing is being decoded, nor about to be.
Future<void> _still(WidgetTester tester) async {
  var idle = 0;
  await untilReal(tester, () {
    idle = imageCache.pendingImageCount == 0 ? idle + 1 : 0;
    return idle > 10;
  }, what: 'the table to have its pictures');
}

/// The lobby is [body] now, up to the first frame with [name] in it.
Future<void> _joins(
  WidgetTester tester,
  TableSetup s,
  Map<String, dynamic> body,
  String name,
) async {
  expect(find.text(name), findsNothing);
  s.event(
    withValues(ContractSamples.map('ws/lobby/lobby_update_joined'), {
      'data': body,
    }),
  );
  for (var i = 0; i < 20 && find.text(name).evaluate().isEmpty; i++) {
    await tester.pump();
  }
}

/// The emblem in [name]'s row, decoded in the frame up now. A new row, the
/// last: one drawn before keeps its old picture until the new one is in.
void _emblemShown(WidgetTester tester, String name) {
  final emblem = find.descendant(
    of: find.ancestor(of: find.text(name), matching: find.byType(PlayerRow)),
    matching: find.byType(RawImage),
  );
  expect(
    tester.widget<RawImage>(emblem).image,
    isNotNull,
    reason: '$name\'s emblem is an empty circle in their first frame',
  );
}

void main() {
  for (final (viewer, seated, friend) in [
    ('Ana', 1, 'Ben'),
    ('Ana', 9, 'Jon'),
    ('Ben', 2, 'Cleo'),
    ('Ben', 9, 'Jon'),
  ]) {
    for (final ratio in const [2.0, 2.625, 3.0]) {
      testWidgets('$friend joins the $seated on $viewer\'s phone (by $ratio) '
          'with their emblem', (tester) async {
        tester.view.physicalSize = const Size(412, 915) * ratio;
        tester.view.devicePixelRatio = ratio;
        addTearDown(tester.view.reset);
        imageCache
          ..clear()
          ..clearLiveImages();
        final s = await TableSetup.pump(
          tester,
          lobby: _table(seated),
          viewer: viewer,
        );
        await _still(tester);
        await _joins(tester, s, _table(seated + 1), friend);
        _emblemShown(tester, friend);
        await s.close(tester);
      });
    }
  }

  testWidgets('a practice player sits down with their emblem too', (
    tester,
  ) async {
    imageCache
      ..clear()
      ..clearLiveImages();
    final table = v2Lobby('detail_practice_guest');
    final players = (table['players'] as List).cast<Map<String, dynamic>>();
    final teapot = players.singleWhere((p) => p['token'] == 'teapot');
    final others = [...players]..remove(teapot);
    final s = await TableSetup.pump(
      tester,
      lobby: withValues(table, {'players': others}),
      viewer: 'Quin',
    );
    await _still(tester);
    final joined = withValues(table, {
      'players': [...others, teapot],
    });
    await _joins(tester, s, joined, 'Teapot');
    _emblemShown(tester, 'Teapot');
    await s.close(tester);
  });
}
