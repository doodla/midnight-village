import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/board/board_pictures.dart';
import 'package:midnight_village/design_system/skin/art_set.dart';
import 'package:midnight_village/design_system/skin/card_back.dart';
import 'package:midnight_village/design_system/skin/skin_id.dart';

/// The painted night's pictures read ahead of a speed trial: each once, and
/// none left in memory once they are let go of, however early that is.
void main() {
  final art = SkinId.fallback.skin.art;

  /// Pictures alive, by what the engine says of each.
  late int alive;

  setUp(() {
    alive = 0;
    ui.Image.onCreate = (_) => alive++;
    ui.Image.onDispose = (_) => alive--;
  });
  tearDown(() {
    BoardAhead.letGo();
    ui.Image.onCreate = ui.Image.onDispose = null;
  });

  Future<void> night(AssetBundle bundle) => BoardAhead.night(
    art,
    screen: const Size(411, 823),
    back: CardBack.forGame('a game'),
    tokens: TokenId.people.take(2),
    faces: const [],
    bundle: bundle,
  );

  testWidgets('asked for twice at once, each picture is read once', (
    tester,
  ) async {
    final bundle = _Bundle();
    await tester.runAsync(() => Future.wait([night(bundle), night(bundle)]));
    expect(bundle.read, isNotEmpty);
    expect(bundle.read.toSet(), hasLength(bundle.read.length));
    expect(BoardAhead.held, bundle.read.length);
    BoardAhead.letGo();
    expect(alive, 0);
  });

  testWidgets('let go of while they are read, none stays', (tester) async {
    final bundle = _Bundle();
    await tester.runAsync(() async {
      final reading = night(bundle);
      BoardAhead.letGo();
      await reading;
    });
    expect(bundle.read, isNotEmpty);
    expect(BoardAhead.held, 0);
    expect(alive, 0);
  });

  testWidgets(
    'let go of and asked for again at once, the second has them all',
    (tester) async {
      final bundle = _Bundle();
      await tester.runAsync(() async {
        final first = night(bundle);
        BoardAhead.letGo();
        await Future.wait([first, night(bundle)]);
      });
      expect(BoardAhead.held, bundle.read.toSet().length);
      expect(alive, BoardAhead.held);
    },
  );

  testWidgets('one that did not come is an error, and only it is read again', (
    tester,
  ) async {
    final bundle = _Bundle()..lost = TokenId.people.first;
    final missing = art.token(TokenId.people.first).path;
    await tester.runAsync(() async {
      await expectLater(night(bundle), throwsA(anything));
      // The others were on their way still.
      await Future<void>.delayed(const Duration(seconds: 1));
      bundle
        ..lost = null
        ..read.clear();
      await night(bundle);
    });
    expect(bundle.read, [missing]);
    expect(alive, BoardAhead.held);
  });
}

class _Bundle extends CachingAssetBundle {
  final read = <String>[];
  TokenId? lost;

  @override
  Future<ByteData> load(String key) {
    read.add(key);
    final lost = this.lost;
    if (lost != null && key == SkinId.fallback.skin.art.token(lost).path) {
      throw FlutterError('not there: $key');
    }
    return rootBundle.load(key);
  }
}
