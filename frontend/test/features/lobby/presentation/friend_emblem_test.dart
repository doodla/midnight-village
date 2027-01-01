// A friend who joins 02 has their emblem in the frame their name first
// appears in: every emblem the server can still hand out is decoded while
// the table is up (`ArtAhead.table`), at the size a row draws it. Their files
// are asked for at once, after 02's own pictures, each once; one that is
// silent or lost holds up neither the others nor the table's tune.

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/load_once_bundle.dart';
import 'package:midnight_village/design_system/primitives/player_row.dart';
import 'package:midnight_village/design_system/primitives/player_token.dart';
import 'package:midnight_village/design_system/skin/art_set.dart';
import 'package:midnight_village/design_system/skin/skin_id.dart';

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

/// The emblems in [tokens] not decoded yet at the size 02 draws them.
Future<Set<TokenId>> _undecoded(
  WidgetTester tester,
  Iterable<TokenId> tokens, [
  AssetBundle? bundle,
]) async {
  final ratio = tester.view.devicePixelRatio;
  final config = ImageConfiguration(
    bundle: bundle ?? rootBundle,
    devicePixelRatio: ratio,
  );
  final left = <TokenId>{};
  for (final token in tokens) {
    final key = await SkinId.fallback.skin.art
        .token(token)
        .decodedFor(Size.square(TokenSize.lobby.size), ratio)
        .obtainKey(config);
    final status = imageCache.statusForKey(key);
    if (!status.tracked || status.pending) left.add(token);
  }
  return left;
}

/// Every emblem in [tokens] is decoded.
Future<void> _ready(
  WidgetTester tester,
  Iterable<TokenId> tokens, [
  AssetBundle? bundle,
]) async {
  var left = tokens.toSet();
  await untilReal(tester, () {
    _undecoded(tester, tokens, bundle).then((now) => left = now).ignore();
    return left.isEmpty;
  }, what: 'the emblems to be decoded before their friends join');
}

/// The app's files over a line the test holds: an emblem's file comes when
/// its [gates] opens, and the first read of one in [lost] fails.
class _Line extends CachingAssetBundle {
  _Line({Iterable<TokenId> held = const [], this.lost = const {}})
    : gates = {for (final token in held) token: Completer<void>()};

  final Map<TokenId, Completer<void>> gates;
  final Set<TokenId> lost;

  /// Every picture asked for, in order.
  final asked = <String>[];

  int times(TokenId token) =>
      asked.where((path) => path == _path(token)).length;

  @override
  Future<ByteData> load(String key) async {
    if (key.contains('/skins/')) asked.add(key);
    for (final token in TokenId.values) {
      if (key != _path(token)) continue;
      if (lost.contains(token) && times(token) == 1) {
        throw FlutterError('lost: $key');
      }
      await gates[token]?.future;
    }
    return rootBundle.load(key);
  }
}

String _path(TokenId token) => SkinId.fallback.skin.art.token(token).path;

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
        await _ready(tester, TokenId.people);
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
    await _ready(tester, TokenId.values);
    final joined = withValues(table, {
      'players': [...others, teapot],
    });
    await _joins(tester, s, joined, 'Teapot');
    _emblemShown(tester, 'Teapot');
    await s.close(tester);
  });

  group('on a slow line', () {
    /// Ana alone at her table (her own emblem the crow, Ben's the hare), over [line].
    Future<(TableSetup, AssetBundle)> alone(
      WidgetTester tester,
      _Line line,
    ) async {
      imageCache
        ..clear()
        ..clearLiveImages();
      final bundle = LoadOnceBundle(line);
      final s = await TableSetup.pump(
        tester,
        lobby: _table(1),
        viewer: 'Ana',
        bundle: bundle,
      );
      return (s, bundle);
    }

    final friends = [...TokenId.people]..remove(TokenId.crow);

    for (final (how, line) in [
      ('silent', () => _Line(held: [TokenId.hare])),
      ('lost', () => _Line(lost: {TokenId.hare})),
    ]) {
      testWidgets('a $how file holds up no other emblem, nor the tune', (
        tester,
      ) async {
        final files = line();
        final (s, bundle) = await alone(tester, files);
        final others = [...TokenId.people]..remove(TokenId.hare);
        await _ready(tester, others, bundle);
        await untilReal(
          tester,
          () => imageCache.pendingImageCount == 0,
          what: 'no picture to be on its way (`TableSound`)',
        );
        expect(await _undecoded(tester, TokenId.people, bundle), {
          TokenId.hare,
        });
        expect([
          for (final t in TokenId.people) files.times(t),
        ], List.filled(10, 1));

        // Its friend comes: their row has it as soon as the line gives it.
        await _joins(tester, s, _table(2), 'Ben');
        files.gates[TokenId.hare]?.complete();
        await _ready(tester, [TokenId.hare], bundle);
        await tester.pump();
        _emblemShown(tester, 'Ben');
        expect(files.times(TokenId.hare), how == 'lost' ? 2 : 1);
        await s.close(tester);
      });
    }

    testWidgets('all late: asked for at once, each once, after 02\'s own '
        'pictures, and decoded as they come', (tester) async {
      final files = _Line(held: friends);
      final (s, bundle) = await alone(tester, files);
      await untilReal(
        tester,
        () => friends.every((token) => files.times(token) == 1),
        what: 'every file to be asked for while none has come',
      );
      expect(files.asked.toSet(), hasLength(files.asked.length));
      expect(files.asked.sublist(files.asked.length - friends.length), [
        for (final token in friends) _path(token),
      ]);

      for (final token in friends.reversed) {
        files.gates[token]!.complete();
        await _ready(tester, [token], bundle);
      }
      expect(files.asked.toSet(), hasLength(files.asked.length));
      await s.close(tester);
    });
  });
}
