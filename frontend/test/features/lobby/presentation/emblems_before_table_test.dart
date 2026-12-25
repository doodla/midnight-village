// A friend on a slow line has every emblem of the table, their own included,
// in the table's first frame: the files are asked for before they are at it
// (`startArt`), and never in front of the table's own read. The line here hands
// over a round of answers at a time: what was asked for (files and requests)
// before the last round came back.

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' show TextField;
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/load_once_bundle.dart';
import 'package:midnight_village/design_system/primitives/player_row.dart';
import 'package:midnight_village/design_system/primitives/player_token.dart';
import 'package:midnight_village/design_system/skin/art_set.dart';
import 'package:midnight_village/design_system/skin/skin_id.dart';
import 'package:midnight_village/design_system/skin_loader.dart';
import 'package:midnight_village/features/game/presentation/shell/start_art.dart';
import 'package:midnight_village/features/game/presentation/table_screen.dart';
import 'package:midnight_village/features/lobby/presentation/last_seat.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/contract/server_json.dart' show withValues;
import '../../../helpers/finger.dart';
import '../../../helpers/mock_http_client.dart';
import '../../../helpers/one_browser.dart' show tokenOf;
import '../../../helpers/real_wait.dart';
import '../../../helpers/table_setup.dart';

final _art = SkinId.fallback.skin.art;
final _emblems = {for (final t in TokenId.people) _art.token(t).path: t};

/// The app's pictures, and its list of them, over the line: each comes with the
/// next [round], or with a later one when more than [places] wait (a browser on
/// HTTP/1.1 has six files on their way at a time, the first asked for first).
class _Files extends CachingAssetBundle {
  _Files(this.places);

  final int places;
  final asked = <String>[];
  final _waiting = <(String, Completer<void>)>[];

  bool get waits => _waiting.isNotEmpty;

  /// The files that came: all there is room for, or the first [only].
  List<String> round({int? only}) {
    final now = _waiting.take(only ?? places).toList();
    _waiting.removeRange(0, now.length);
    for (final (_, comes) in now) {
      comes.complete();
    }
    return [for (final (path, _) in now) path];
  }

  @override
  Future<ByteData> load(String key) async {
    final picture = key.contains('/skins/');
    if (picture) asked.add(key);
    if (picture || key.startsWith('AssetManifest')) {
      final comes = Completer<void>();
      _waiting.add((key, comes));
      await comes.future;
    }
    return rootBundle.load(key);
  }

  List<String> get askedEmblems => [...asked.where(_emblems.containsKey)];
}

/// The phone, its pictures and its server on one line.
class _Phone {
  _Phone({int places = 1000}) : files = _Files(places);

  final _Files files;
  late final AssetBundle bundle = LoadOnceBundle(files);
  late final TableSetup setup;
  final _held = <HeldReplies>[];
  bool started = false;

  /// Opens the app as `main` does: the app, and its art's start.
  Future<void> open(
    WidgetTester tester, {
    required List<(String, String)> held,
    Map<String, dynamic>? lobby,
    String? viewer,
    void Function(TableSetup)? before,
  }) async {
    imageCache
      ..clear()
      ..clearLiveImages();
    setup = await TableSetup.pump(
      tester,
      lobby: lobby,
      viewer: viewer,
      realAuth: true,
      bundle: bundle,
      settle: false,
      before: (s) {
        for (final (method, path) in held) {
          _held.add(s.http.hold(method: method, path: path));
        }
        before?.call(s);
        start(tester);
      },
    );
    await tester.pump(Duration.zero);
  }

  /// The art's start, before the first frame, as in `main`.
  void start(WidgetTester tester) {
    final ratio = tester.view.devicePixelRatio;
    unawaited(
      startArt(
        loader: SkinLoader(bundle: bundle, devicePixelRatio: () => ratio),
      ).whenComplete(() => started = true),
    );
  }

  /// Rounds until all the start asks for is in.
  Future<int> toTheEnd(WidgetTester tester) async {
    for (var rounds = 0; ; rounds++) {
      await untilReal(
        tester,
        () => started || files.waits,
        what: 'the start to go on',
      );
      if (started && !files.waits) return rounds;
      await round(tester);
    }
  }

  bool get asks => _held.any((replies) => replies.length > 0);

  /// The line brings all that waits, the pictures first.
  Future<void> round(WidgetTester tester, {bool pictures = true}) async {
    final answers = [for (final h in _held) (h, h.length)];
    if (pictures) {
      await decoded(tester, files.round());
    }
    for (final (replies, count) in answers) {
      for (var i = 0; i < count; i++) {
        replies.release();
      }
    }
  }

  Future<void> decoded(WidgetTester tester, List<String> paths) async {
    final ratio = tester.view.devicePixelRatio;
    final config = ImageConfiguration(bundle: bundle, devicePixelRatio: ratio);
    final keys = [
      for (final path in paths.where(_emblems.containsKey))
        await _art
            .token(_emblems[path]!)
            .decodedFor(Size.square(TokenSize.lobby.size), ratio)
            .obtainKey(config),
    ];
    await untilReal(
      tester,
      () => keys.map(imageCache.statusForKey).every((s) => s.keepAlive),
      what: 'the emblems that came to be decoded',
    );
  }

  /// Rounds until the table's first frame.
  Future<int> toTheTable(WidgetTester tester, {bool pictures = true}) async {
    bool shown() => find.byType(PlayerRow).evaluate().isNotEmpty;
    for (var rounds = 0; ; rounds++) {
      for (var i = 0; i < 100 && !asks && !shown(); i++) {
        await tester.pump(Duration.zero);
      }
      if (shown()) return rounds;
      expect(asks, isTrue, reason: 'no table, and nothing asked for');
      await round(tester, pictures: pictures);
    }
  }
}

/// How many of the table's rows have their emblem in the frame up now.
(int, int) _shown(WidgetTester tester) {
  final rows = find.byType(PlayerRow);
  final emblems = tester.widgetList<RawImage>(
    find.descendant(of: rows, matching: find.byType(RawImage)),
  );
  return (emblems.where((e) => e.image != null).length, rows.evaluate().length);
}

/// Ana's table of five, Ben at it; and her table as Ben's join answers it.
final _table = v2Lobby('detail_auto_deck_5');
final _joined = v2Lobby('joined');
final _code = _joined['code'] as String;

/// The table Ana has just opened, alone at it.
final _opened = v2Lobby('created_with_defaults');
final _ana = (_opened['players'] as List).single as Map<String, dynamic>;
final _anas = TokenId.fromServer(_ana['token'] as String);

/// The new account of [name], a member of [table].
Map<String, dynamic> _account(String name, Map<String, dynamic> table) =>
    withValues(ContractSamples.map('http/auth/guest_created'), {
      'user': {'id': memberId(table, name), 'display_name': name},
    });

const _guest = ('POST', '/auth/guest/');
final _join = ('POST', '/lobbies/$_code/join/');

/// Ben, new to the app, on 01.
Future<_Phone> _ben(WidgetTester tester, {int places = 1000}) async {
  final phone = _Phone(places: places);
  await phone.open(
    tester,
    held: [_guest, _join],
    before: (s) => s.http
      ..answer(_guest.$1, _guest.$2, _account('Ben', _joined), status: 201)
      ..answer(_join.$1, _join.$2, _joined),
  );
  return phone;
}

Future<void> _joins(WidgetTester tester, _Phone phone) async {
  final s = phone.setup;
  await tester.enterText(find.byType(TextField).first, 'Ben');
  await tester.pump(Duration.zero);
  await pressLikeAFinger(tester, find.text(JoinCopy.joinTable));
  await s.settle(tester);
  await tester.enterText(find.byType(TextField).last, _code);
  await tester.pump(Duration.zero);
  s.sitAt(_joined, 'Ben');
  await pressLikeAFinger(tester, find.text(JoinCopy.join));
}

void main() {
  setUp(forgetRestoredLocalSteps);
  tearDown(forgetRestoredLocalSteps);

  testWidgets('a friend on 01 joins: every emblem is in the table\'s first '
      'frame, their own too', (tester) async {
    final phone = await _ben(tester);
    // While they type, everything the start asks for comes.
    await phone.toTheEnd(tester);
    expect(phone.files.asked.first, _art.streetDoor.path);

    await _joins(tester, phone);
    expect(await phone.toTheTable(tester), 2, reason: 'the account, the join');
    final (shown, rows) = _shown(tester);
    expect(rows, 2);
    expect(shown, rows, reason: 'empty circles in the table\'s first frame');
    expect(phone.files.askedEmblems.toSet(), hasLength(10));
    expect(phone.files.askedEmblems, hasLength(10), reason: 'each once');
    await phone.setup.close(tester);
  });

  testWidgets('the join never waits for a picture', (tester) async {
    final phone = await _ben(tester);
    await _joins(tester, phone);
    expect(await phone.toTheTable(tester, pictures: false), 2);
    phone.files.round();
    await phone.setup.close(tester);
  });

  for (final (which, trips) in [('', 1), (', its sign-in run out', 2)]) {
    testWidgets('a reload at the table$which: no emblem stands in front of '
        'the table\'s own read, and all are in two rounds after it', (
      tester,
    ) async {
      final code = _table['code'] as String;
      final ben = memberId(_table, 'Ben');
      // ignore: invalid_use_of_visible_for_testing_member
      SharedPreferences.setMockInitialValues({
        '${LastSeat.prefix}$ben:$code': '1',
      });
      await restoreLocalSteps();
      final phone = _Phone(places: 6);
      const renewal = ('POST', '/auth/token/refresh/');
      await phone.open(
        tester,
        lobby: _table,
        viewer: 'Ben',
        held: [('GET', '/me/table/'), ('GET', '/lobbies/$code/'), renewal],
        before: (s) {
          s.http.answer(
            renewal.$1,
            renewal.$2,
            ContractSamples.map('http/auth/token_refreshed'),
          );
          if (trips == 2) {
            s.saved['access_token'] = tokenOf(ben, 'old', ends: DateTime(2020));
          }
        },
      );
      final table = phone._held.first;
      Future<void> asked(HeldReplies request) async {
        for (var i = 0; i < 100 && request.length == 0; i++) {
          await tester.pump(Duration.zero);
          if (request.length == 0) {
            expect(phone.files.askedEmblems, isEmpty, reason: 'in front');
          }
        }
        expect(request.length, 1);
      }

      if (trips == 2) {
        final renewed = phone._held.last;
        await asked(renewed);
        // As a browser has them: 01's picture, the new sign-in, the list.
        phone.files.round(only: 1);
        for (var i = 0; i < 5; i++) {
          await tester.pump(Duration.zero);
        }
        expect(phone.files.askedEmblems, isEmpty, reason: 'in front');
        renewed.release();
      }
      await asked(table);
      await tester.pump(Duration.zero);
      expect(phone.files.asked.first, _art.streetDoor.path);

      expect(await phone.toTheTable(tester), 1);
      for (var after = 0; after < 2 && _shown(tester) != (5, 5); after++) {
        await untilReal(
          tester,
          () => phone.files.waits,
          what: 'the emblems to be asked for',
        );
        await phone.round(tester);
        await tester.pump(Duration.zero);
      }
      expect(_shown(tester), (5, 5));
      while (phone.files.waits) {
        await phone.round(tester);
      }
      await phone.setup.close(tester);
    });
  }

  testWidgets('a reload in a game asks for no emblem: nothing is ahead of the '
      'player\'s card', (tester) async {
    // ignore: invalid_use_of_visible_for_testing_member
    SharedPreferences.setMockInitialValues({
      '${LastSeat.prefix}1:$_code|7d3f2c1a-5b8e-4c2d-9a6f-1e0b3c4d5e6f': '1',
    });
    await restoreLocalSteps();
    imageCache
      ..clear()
      ..clearLiveImages();
    await tester.pumpWidget(const SizedBox());
    final phone = _Phone(places: 6)..start(tester);
    final rounds = await phone.toTheEnd(tester);
    expect(phone.files.askedEmblems, isEmpty);
    final secrets = phone.files.asked.length - 1;
    expect(
      rounds,
      2 + (secrets / 6).ceil(),
      reason: '01\'s picture, the list of pictures, then the secrets\'',
    );
  });

  group('six files at a time, and no time spent on 01:', () {
    testWidgets('a friend who joins sees every emblem a round after the '
        'table, as if nothing else were asked for', (tester) async {
      final phone = await _ben(tester, places: 6);
      await _joins(tester, phone);
      await phone.toTheTable(tester);
      await phone.round(tester);
      await tester.pump(Duration.zero);
      final (shown, rows) = _shown(tester);
      expect(shown, rows);
      while (phone.files.waits) {
        await phone.round(tester);
      }
      await phone.setup.close(tester);
    });

    for (final emblem in TokenId.people.where((t) => t != _anas)) {
      testWidgets('the friend at a new table (the ${emblem.name}) has theirs '
          'a round after they sit down', (tester) async {
        const start = ('POST', '/lobbies/');
        final phone = _Phone(places: 6);
        await phone.open(
          tester,
          held: [_guest, start],
          before: (s) => s.http
            ..answer(
              _guest.$1,
              _guest.$2,
              _account('Ana', _opened),
              status: 201,
            )
            ..answer(start.$1, start.$2, _opened, status: 201),
        );
        await tester.enterText(find.byType(TextField).first, 'Ana');
        await tester.pump(Duration.zero);
        phone.setup.sitAt(_opened, 'Ana');
        await pressLikeAFinger(tester, find.text(JoinCopy.startTable));
        await phone.toTheTable(tester);

        final ben = withValues(_ana, {
          'user': {'id': 55, 'display_name': 'Ben'},
          'token': emblem.name,
        });
        final both = withValues(_opened, {
          'players': [_ana, ben],
          // Newer than any answer the stand-in server has numbered.
          'rev': 100,
        });
        for (var i = 0; i < 20 && find.text('Ben').evaluate().isEmpty; i++) {
          phone.setup.event(
            withValues(ContractSamples.map('ws/lobby/lobby_update_joined'), {
              'data': both,
            }),
          );
          await tester.pump(Duration.zero);
        }
        expect(find.text('Ben'), findsOneWidget);
        await phone.round(tester);
        await tester.pump(Duration.zero);
        expect(_shown(tester), (2, 2));
        while (phone.files.waits) {
          await phone.round(tester);
        }
        await phone.setup.close(tester);
      });
    }
  });
}
