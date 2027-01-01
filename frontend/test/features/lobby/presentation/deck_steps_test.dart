import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/primitives/value_stepper.dart';
import 'package:midnight_village/features/lobby/domain/lobby_state.dart';
import 'package:midnight_village/features/lobby/presentation/lobby_notifier.dart';

import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/contract/server_json.dart';
import '../../../helpers/finger.dart';
import '../../../helpers/mock_http_client.dart';
import '../../../helpers/table_setup.dart';

Finder _row(String label) =>
    find.byWidgetPredicate((w) => w is LabelledStepper && w.label == label);

String _value(WidgetTester tester, String label) =>
    tester.widget<LabelledStepper>(_row(label)).stepper.value;

// Keep the first reply held so the step on the glass and the command sent
// can be checked independently.
Future<void> _atPlus(
  WidgetTester tester,
  Map<String, dynamic> lobby,
  String label,
  Future<void> Function(TableSetup, TestGesture) check,
) async {
  tester.view
    ..physicalSize = const Size(390, 844)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final s = await TableSetup.pump(
    tester,
    lobby: lobby,
    viewer: (lobby['host'] as Map)['display_name'] as String,
  );
  try {
    final edit = find.text(TableCopy.editDeck);
    await tester.ensureVisible(edit);
    await tester.pump();
    await pressLikeAFinger(tester, edit);
    await s.settle(tester);
    final plus = find.descendant(
      of: _row(label),
      matching: find.byIcon(Icons.add),
    );
    await tester.ensureVisible(plus);
    await tester.pumpAndSettle();
    expect(plus.hitTestable(), findsOneWidget);
    await check(s, await tester.startGesture(tester.getCenter(plus)));
  } finally {
    await s.close(tester);
  }
}

Future<void> _hold(WidgetTester tester) async {
  for (var i = 0; i < fingerFrames; i++) {
    await tester.pump(fingerFrame);
  }
}

void _holdPatch(TableSetup s) {
  s.http.hold(method: 'PATCH', path: '/lobbies/${s.code}/');
  s.answerPatch(ContractSamples.map('http/lobby/settings_deck_chip'));
}

Map<String, dynamic> _look(Map<String, dynamic> lobby, int seconds) =>
    withValues(lobby, {
      for (final field in ['settings', 'lengths'])
        field: withValues(lobby[field] as Map<String, dynamic>, {
          Length.look.key: seconds,
        }),
    });

void main() {
  testWidgets('a new Doppelganger row cannot take a finger on Look', (
    tester,
  ) async {
    final nine = v2Lobby('detail_auto_deck_9');
    // Keep the same host and five seats as four friends join.
    final five = withValues(v2Lobby('detail_auto_deck_5'), {
      'code': nine['code'],
      'host': nine['host'],
      'original_host_id': nine['original_host_id'],
      'players': (nine['players'] as List).take(5).toList(),
    });
    await _atPlus(tester, five, DeckCopy.look, (s, plus) async {
      _holdPatch(s);
      expect(_row('Doppelganger'), findsNothing);
      await _hold(tester);
      s.event(
        withValues(ContractSamples.map('ws/lobby/lobby_update_auto_deck_9'), {
          'data': nine,
        }),
      );
      await tester.idle();
      await tester.pump();
      expect(_row('Doppelganger'), findsOneWidget);
      await plus.up();
      await tester.pump();
      expect(s.patches, [
        {Length.look.key: 35},
      ]);
      expect(_value(tester, DeckCopy.look), '35 s');
      expect(_value(tester, 'Doppelganger'), '20 s');
    });
  });

  for (final (seconds, most) in [(45, 120), (30, 30)]) {
    testWidgets('Look uses $seconds of $most before the next frame', (
      tester,
    ) async {
      final lobby = v2Lobby('detail_deck_classic_7');
      await _atPlus(tester, lobby, DeckCopy.look, (s, plus) async {
        _holdPatch(s);
        await _hold(tester);
        final changed = withValues(_look(lobby, seconds), {
          'length_ranges': withValues(
            lobby['length_ranges'] as Map<String, dynamic>,
            {
              Length.look.key: [0, most],
            },
          ),
        });
        s.event(
          withValues(ContractSamples.map('ws/lobby/lobby_update_joined'), {
            'data': changed,
          }),
        );
        await tester.idle();
        final latest = s.container(tester).read(lobbyProvider(s.code)).value!;
        expect(latest.secondsOf(Length.look), seconds);
        expect(latest.rangeOf(Length.look), (0, most));
        expect(_value(tester, DeckCopy.look), '30 s');
        await plus.up();
        await tester.pump();
        expect(s.patches, [
          if (seconds < most) {Length.look.key: 50},
        ]);
        expect(_value(tester, DeckCopy.look), seconds < most ? '50 s' : '30 s');
        final row = tester.widget<LabelledStepper>(_row(DeckCopy.look));
        expect(row.stepper.onHigher != null, seconds < most);
      });
    });
  }

  for (final frame in [true, false]) {
    testWidgets('a friend joins as Players lifts, frame before lift $frame', (
      tester,
    ) async {
      final lobby = v2Lobby('detail_deck_simple_7');
      await _atPlus(tester, lobby, DeckCopy.players, (s, plus) async {
        _holdPatch(s);
        await _hold(tester);
        final joined = ContractSamples.map('ws/lobby/lobby_update_joined');
        s.event(
          withValues(joined, {
            'data': withValues(lobby, {
              'players': (joined['data'] as Map)['players'],
              'seats_range': [8, 10],
            }),
          }),
        );
        await tester.idle();
        if (frame) await tester.pump();
        await plus.up();
        await tester.pump();
        expect(s.patches, [
          {'seats': 8},
        ]);
        expect(_value(tester, DeckCopy.players), '8');
      });
    });

    for (final label in [DeckCopy.look, DeckCopy.practice]) {
      testWidgets('$label plus then minus, frame between lifts $frame', (
        tester,
      ) async {
        // Practice is answered by its own POST. The settings PATCH has a
        // separate recorded response without practice seats.
        final practice = label == DeckCopy.practice;
        final lobby = v2Lobby(practice ? 'practice_two' : 'settings_deck_chip');
        await _atPlus(tester, lobby, label, (s, plus) async {
          final method = practice ? 'POST' : 'PATCH';
          final path = '/lobbies/${s.code}/${practice ? 'practice/' : ''}';
          final held = s.http.hold(method: method, path: path);
          s.http.answer(
            method,
            path,
            practice ? v2Lobby('practice_three') : _look(lobby, 35),
          );
          final less = find.descendant(
            of: _row(label),
            matching: find.byIcon(Icons.remove),
          );
          expect(less.hitTestable(), findsOneWidget);
          final minus = await tester.startGesture(tester.getCenter(less));
          await _hold(tester);
          await plus.up();
          if (frame) await tester.pump();
          await minus.up();
          await tester.pump();
          expect(held.length, 1);
          expect(_value(tester, label), practice ? '2' : '30 s');
          s.http.stopHolding(method: method, path: path);
          s.http.answer(method, path, lobby);
          held.release();
          await s.settle(tester);
          if (practice) {
            expect(
              [
                for (final r in s.http.requests)
                  if (r.method == method && r.path.endsWith('/practice/'))
                    r.data,
              ],
              [
                {'count': 3},
                {'count': 2},
              ],
            );
          } else {
            expect(s.patches, [
              {Length.look.key: 35},
              {Length.look.key: 30},
            ]);
          }
          expect(_value(tester, label), practice ? '2' : '30 s');
        });
      });
    }
  }
}
