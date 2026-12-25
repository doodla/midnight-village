import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/storage/device_preferences.dart';
import 'package:midnight_village/features/game/domain/game_me.dart';
import 'package:midnight_village/features/evenings/evenings.dart';
import 'package:midnight_village/features/game/domain/game_outcome.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/contract/contract_samples.dart';

/// What the phone remembers of finished games, and what it never does.
final _body = ContractSamples.map('http/game/results_five');
final _five = GameOutcome.fromJson(_body);
final _ana = (_body['players'] as List).first['player_id'] as int;

void main() {
  late DateTime now;
  Evenings open() => Evenings(DevicePreferences(), now: () => now);
  Future<void> keep(
    Evenings evenings,
    String id, {
    GamePhase phase = GamePhase.results,
    int? me,
  }) => evenings.keep(id, _five, phase: phase, me: me ?? _ana);

  setUp(() {
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({});
    now = DateTime(2026, 12, 24, 21);
  });

  test('a finished game is kept as the end board shows it, once', () async {
    await keep(open(), 'g1');
    await keep(open(), 'g1');
    final game = (await open().games()).single;
    expect(game.day, DateTime(2026, 12, 24));
    final cleo = game.friends.singleWhere((f) => f.name == 'Cleo');
    expect((cleo.dealt, cleo.hanged, cleo.won), ('werewolf', true, false));
    expect(game.friends.singleWhere((f) => f.name == 'Ana').vote, cleo.id);
  });

  test('a card of a running game never gets in, whatever body arrives in '
      'any phase before the results', () async {
    for (final phase in GamePhase.values) {
      if (phase == GamePhase.results) continue;
      await keep(open(), 'g1', phase: phase);
      expect(await open().games(), isEmpty, reason: '$phase');
    }
  });

  test('only what the board shows everybody is written: no night actions, no '
      'code, no reason', () async {
    await keep(open(), 'g1');
    final kept = await DevicePreferences().readStrings('');
    expect(kept, hasLength(1));
    for (final word in ['night', 'action', 'center', 'code', 'wave', 'token']) {
      expect(kept.values.single, isNot(contains(word)));
    }
  });

  test('not on a phone that did not play it, and never a practice '
      'player', () async {
    await keep(open(), 'g1', me: 999);
    expect(await open().games(), isEmpty);

    final body = ContractSamples.map('http/game/results_practice');
    final players = (body['players'] as List).cast<Map<String, dynamic>>();
    final people = [
      for (final p in players)
        if (p['practice'] != true) p['display_name'],
    ];
    await open().keep(
      'g2',
      GameOutcome.fromJson(body),
      phase: GamePhase.results,
      me: players.firstWhere((p) => p['practice'] != true)['player_id'] as int,
    );
    final kept = await open().games();
    expect([
      for (final g in kept) ...g.friends.map((f) => f.name),
    ], people.length < 2 ? isEmpty : people);
  });

  test('the last evening: who else was there, also past midnight', () async {
    expect(await open().last(), isNull);
    now = DateTime(2026, 12, 10, 21);
    await keep(open(), 'before');
    now = DateTime(2026, 12, 24, 23);
    await keep(open(), 'g1');
    now = DateTime(2026, 12, 25, 1);
    await keep(open(), 'g2');
    final last = (await open().last())!;
    expect(last.day, DateTime(2026, 12, 24));
    expect(last.friends, hasLength(4));
    expect(last.friends, isNot(contains('Ana')));
    await open().forget();
    expect(await open().last(), isNull);
  });

  test('forget takes everything; an end board still open, here or in another '
      'tab, cannot write it back; the next game is kept', () async {
    final here = open();
    await keep(here, 'g1');
    await keep(here, 'g2');
    await here.forget();
    expect(await here.games(), isEmpty);
    await keep(here, 'g2');
    await keep(open(), 'g1');
    expect(await open().games(), isEmpty);
    await keep(open(), 'g3');
    expect(await open().games(), hasLength(1));
  });

  test('undo brings it back whole, beside a game kept since', () async {
    final evenings = open();
    await keep(evenings, 'g1');
    final gone = await evenings.forget();
    expect(gone.isEmpty, isFalse);
    await keep(evenings, 'g2');
    await evenings.undo(gone);
    expect(await evenings.games(), hasLength(2));
    // And it can be forgotten again.
    await evenings.forget();
    await keep(evenings, 'g1');
    expect(await evenings.games(), isEmpty);
  });

  test('the last hundred games, none older than a year', () async {
    now = DateTime(2025, 6);
    await keep(open(), 'old');
    now = DateTime(2026, 12, 1);
    for (var i = 0; i < 103; i++) {
      now = DateTime(2026, 12, 1).add(Duration(hours: i));
      await keep(open(), 'g$i');
    }
    final games = await open().games();
    expect(games, hasLength(Evenings.mostGames));
    expect(games.last.day.year, 2026);
  });

  test('what another build wrote, or a cut text, is skipped', () async {
    await DevicePreferences().writeString('mv.kept.v1.x', '{"day":');
    await keep(open(), 'g1');
    expect(await open().games(), hasLength(1));
  });

  test('a phone that refuses to store: nothing kept, nothing thrown', () async {
    final evenings = Evenings(
      DevicePreferences(open: () => throw StateError('no storage')),
      now: () => now,
    );
    await keep(evenings, 'g1');
    expect(await evenings.games(), isEmpty);
    expect((await evenings.forget()).isEmpty, isTrue);
  });
}
