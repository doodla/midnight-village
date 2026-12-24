// The start behind 01 (`SkinLoader.prepare(behindOpening: true)`): 01 is on
// the glass before any secret's picture is decoded, the pictures then come
// one a frame and never under a finger, and a phone that needs them sooner
// has them at once.

import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/load_once_bundle.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/design_system/opening_pace.dart';
import 'package:midnight_village/design_system/primitives/art_picture.dart';
import 'package:midnight_village/design_system/primitives/art_precache.dart';
import 'package:midnight_village/design_system/primitives/role_card.dart';
import 'package:midnight_village/design_system/skin/skin_id.dart';
import 'package:midnight_village/design_system/skin_loader.dart';

import '../helpers/drawn_frames.dart';

final _skin = SkinId.fallback.skin;
final _door = _skin.art.streetDoor;

/// The app's files, noting each picture asked for; [lost] never comes, [bad]
/// comes as a page of a Wi-Fi's sign-in, and the list of them all
/// ([AssetManifest], behind every picture's key) fails while [listLost].
class _Files extends AssetBundle {
  final asked = <String>[];
  String? lost;
  String? bad;
  var listLost = false;

  @override
  Future<ByteData> load(String key) async {
    if (key.contains('/skins/')) asked.add(key);
    if (key == lost) throw Exception('lost');
    if (key == bad) {
      return ByteData.sublistView(utf8.encode('<html>Sign in</html>'));
    }
    return rootBundle.load(key);
  }

  @override
  Future<T> loadStructuredBinaryData<T>(
    String key,
    FutureOr<T> Function(ByteData data) parser,
  ) async {
    if (listLost) throw Exception('the list is lost');
    return rootBundle.loadStructuredBinaryData(key, parser);
  }
}

class _Start {
  _Start(this.tester, [_Files? files]) : files = files ?? _Files();

  final WidgetTester tester;
  final _Files files;
  late final bundle = LoadOnceBundle(files);
  late final loader = SkinLoader(bundle: bundle, devicePixelRatio: () => 1);
  var isIn = false;
  var allDecoded = false;

  late final DrawnFrames _frames;

  /// [first]: done with the key of 01's picture, before anything draws it.
  /// Without [shown] no screen draws it at all.
  Future<void> open({
    bool behindOpening = true,
    bool shown = true,
    void Function(Object key)? first,
  }) async {
    imageCache
      ..clear()
      ..clearLiveImages();
    if (first != null) {
      final box = _door.decodeSteps(1).first;
      final config = ImageConfiguration(bundle: bundle, devicePixelRatio: 1);
      first(
        (await tester.runAsync(
          () => _door.decodedFor(box, 1).obtainKey(config),
        ))!,
      );
    }
    await tester.runAsync(() async {
      loader
          .prepare(_skin, behindOpening: behindOpening)
          .whenComplete(() => isIn = true)
          .ignore();
      loader.decoded.whenComplete(() => allDecoded = true).ignore();
    });
    _frames = DrawnFrames.held(tester);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: DefaultAssetBundle(
          bundle: bundle,
          child: shown ? ArtPicture(_door) : const SizedBox(),
        ),
      ),
    );
  }

  /// [count] frames, with real time between them for the files and decodes.
  Future<void> frames(int count) async {
    for (var i = 0; i < count; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  Future<void> until(bool Function() done) async {
    for (var i = 0; i < 300 && !done(); i++) {
      await frames(1);
    }
    expect(done(), isTrue);
  }

  /// The frames asked for, drawn as fast as they can be, until the app has
  /// been at rest a while, or [most]; how many there were.
  Future<int> framesAsked({required int most}) async {
    var asked = 0;
    for (var still = 0; asked < most && still < 100; still++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 2)),
      );
      if (!tester.binding.hasScheduledFrame) continue;
      still = 0;
      asked++;
      await tester.pump(const Duration(milliseconds: 16));
    }
    return asked;
  }

  /// The engine's word that the frames so far have been drawn.
  void drawn() => _frames.tell();

  /// 01 is drawn, and the first secrets' pictures are coming behind it.
  Future<void> behind01() async {
    await frames(30);
    drawn();
    await until(() => isIn);
    for (var i = 0; i < 100 && await secrets() == 0; i++) {
      await frames(1);
    }
  }

  /// How many of the secrets' decodes the image cache holds or has begun.
  Future<int> secrets() async {
    final config = ImageConfiguration(bundle: bundle, devicePixelRatio: 1);
    final keys = <Object>{};
    await tester.runAsync(() async {
      for (final (image, box) in secretArt(_skin)) {
        keys.add(await image.decodedFor(box, 1).obtainKey(config));
      }
    });
    return keys.where((k) => imageCache.statusForKey(k).tracked).length;
  }
}

void main() {
  final all = {
    for (final (image, box) in secretArt(_skin))
      (image.path, image.decodeWidth(box, 1)),
  }.length;

  testWidgets('01 is drawn before any secret\'s picture is decoded; their '
      'files are read meanwhile', (tester) async {
    final start = _Start(tester);
    await start.open();
    await start.frames(30);

    expect(await start.secrets(), 0, reason: 'decoded beside 01');
    expect(start.files.asked.first, _door.path);
    expect(start.files.asked.toSet(), {
      _door.path,
      for (final (image, _) in secretArt(_skin)) image.path,
    });
    expect(start.isIn, isFalse, reason: 'the install would run beside 01');

    start.drawn();
    await start.until(() => start.allDecoded);
    expect(await start.secrets(), all);
  });

  testWidgets('01\'s picture is decoded before the first secret\'s is, 01\'s '
      'frames drawn meanwhile or not', (tester) async {
    final start = _Start(tester);
    final picture = Completer<ImageInfo>();
    await start.open(
      first: (key) => imageCache.putIfAbsent(
        key,
        () => OneFrameImageStreamCompleter(picture.future),
      ),
    );
    for (var i = 0; i < 5; i++) {
      await start.frames(10);
      start.drawn();
    }
    expect(await start.secrets(), 0, reason: 'decoded beside 01\'s picture');
    expect(start.isIn, isFalse);

    final image = await tester.runAsync(() => createTestImage());
    picture.complete(ImageInfo(image: image!));
    await start.behind01();
    await start.until(() => start.allDecoded);
    expect(await start.secrets(), all);
  });

  testWidgets('01 drawn, the page may install what the next visits need, '
      'with most pictures still to come; they come one a frame', (
    tester,
  ) async {
    final start = _Start(tester);
    await start.open();
    await start.behind01();

    var before = await start.secrets();
    expect(before, inInclusiveRange(1, all - 1));
    for (var i = 0; i < 300 && !start.allDecoded; i++) {
      await start.frames(1);
      final now = await start.secrets();
      expect(now - before, lessThanOrEqualTo(1), reason: 'two in one frame');
      before = now;
    }
    expect(before, all);
  });

  testWidgets('behind 01, the pictures of 02\'s deck strip come first: a '
      'player who sits down at once finds them there', (tester) async {
    final begun = <Object>[];
    debugPacedDecode = begun.add;
    addTearDown(() => debugPacedDecode = null);
    final start = _Start(tester);
    await start.open();
    await start.behind01();
    await start.until(() => start.allDecoded);

    final strip = <Object>{};
    final config = ImageConfiguration(
      bundle: start.bundle,
      devicePixelRatio: 1,
    );
    final box = RoleCardSize.thumbSmall.thumbnail!;
    await tester.runAsync(() async {
      for (final role in RoleId.values) {
        final image = _skin.art.role(role);
        strip.add(await image.decodedFor(box, 1).obtainKey(config));
      }
    });
    expect(begun.take(strip.length).toSet(), strip);
    expect(begun.length, all);
  });

  testWidgets('none is decoded under a finger', (tester) async {
    final start = _Start(tester);
    await start.open();
    await start.behind01();

    final finger = await tester.startGesture(const Offset(100, 100));
    await start.frames(3);
    final held = await start.secrets();
    await start.frames(20);
    expect(await start.secrets(), held);

    await finger.up();
    await start.until(() => start.allDecoded);
    expect(await start.secrets(), all);
  });

  testWidgets('a phone that had a seat has every picture without waiting '
      'for 01, and the install follows', (tester) async {
    final start = _Start(tester);
    await start.open(behindOpening: false);
    await start.until(() => start.isIn);
    expect(await start.secrets(), all);
  });

  for (final (moment, on) in [
    ('before 01 is drawn', false),
    ('behind 01, a finger down', true),
  ]) {
    testWidgets('at a table $moment: the rest is decoded at once, and the '
        'install follows', (tester) async {
      final start = _Start(tester);
      await start.open();
      if (on) {
        await start.behind01();
        await tester.startGesture(const Offset(100, 100));
        await start.frames(3);
      } else {
        await start.frames(30);
      }
      expect(await start.secrets(), lessThan(all));

      SkinLoader.hurry();
      await start.frames(1);
      expect(await start.secrets(), all, reason: 'begun in the next frame');
      await start.until(() => start.allDecoded);
      expect(start.isIn, isTrue);
    });
  }

  testWidgets('a hidden page draws nothing: it does not wait for 01', (
    tester,
  ) async {
    final start = _Start(tester);
    await start.open();
    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    addTearDown(
      () => tester.binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.resumed),
    );
    await start.until(() => start.isIn);
    expect(await start.secrets(), all);
  });

  testWidgets('01\'s picture lost: the secrets\' still come, and the '
      'install', (tester) async {
    ArtPicture.debugOnError = null;
    final start = _Start(tester)..files.lost = _door.path;
    await start.open();
    await start.frames(30);
    start.drawn();
    await start.until(() => start.allDecoded);
    expect(start.isIn, isTrue);
    expect(await start.secrets(), all);
  });

  for (final back in [true, false]) {
    testWidgets('the list of the app\'s files lost, '
        '${back ? 'then there again' : 'for good'}: at a table the preparation '
        'still ends${back ? ', the secrets\' pictures in' : ''}', (
      tester,
    ) async {
      final start = _Start(tester)..files.listLost = true;
      await start.open(shown: false);
      await start.frames(10);
      if (back) start.files.listLost = false;
      await start.frames(10);
      expect(start.allDecoded, isFalse);

      SkinLoader.hurry();
      await start.until(() => start.allDecoded && start.isIn);
      start.files.listLost = false;
      expect(await start.secrets(), back ? all : 0);
    });
  }

  testWidgets('the list lost while the secrets\' pictures come, one a frame: '
      'the preparation still ends', (tester) async {
    final start = _Start(tester);
    await start.open();
    await start.behind01();
    start.files.listLost = true;
    await start.until(() => start.allDecoded);
    expect(start.isIn, isTrue);
  });

  for (final (what, files) in [
    ('the engine never says what it has drawn', _Files()),
    ('01\'s picture is no picture', _Files()..bad = _door.path),
  ]) {
    testWidgets('$what: the frames asked for end, the secrets\' pictures '
        'come, and the install', (tester) async {
      ArtPicture.debugOnError = null;
      final start = _Start(tester, files);
      await start.open();
      final asked = await start.framesAsked(most: 2 * framesForReport);
      tester.takeException();
      expect(
        asked,
        inInclusiveRange(framesForReport, framesForReport + 2 * all),
      );
      expect(start.isIn, isTrue);
      expect(start.allDecoded, isTrue);
      expect(await start.secrets(), all);
      expect(tester.binding.hasScheduledFrame, isFalse, reason: 'at rest');
    });
  }
}
