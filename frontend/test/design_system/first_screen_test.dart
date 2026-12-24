// When the web page's launch mark goes (`FirstScreen`): with the engine's word
// that the first screen, its picture in it, is drawn; and never later than the
// moment a screen can be used without that picture.

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/first_screen.dart';
import 'package:midnight_village/design_system/load_once_bundle.dart';
import 'package:midnight_village/design_system/opening_pace.dart';
import 'package:midnight_village/design_system/primitives/art_picture.dart';
import 'package:midnight_village/design_system/skin/skin_id.dart';

import '../helpers/drawn_frames.dart';

final _door = SkinId.fallback.skin.art.streetDoor;

/// The door's file: there, lost, or on its way until [answer] is completed.
class _Files extends AssetBundle {
  final answer = Completer<void>();

  @override
  Future<ByteData> load(String key) async {
    if (key == _door.path) await answer.future;
    return rootBundle.load(key);
  }

  @override
  Future<T> loadStructuredBinaryData<T>(
    String key,
    FutureOr<T> Function(ByteData data) parser,
  ) => rootBundle.loadStructuredBinaryData(key, parser);
}

class _Opening {
  _Opening(this.tester);

  final WidgetTester tester;
  final files = _Files();
  late final _bundle = LoadOnceBundle(files);
  late final DrawnFrames _frames;
  var gone = false;
  Object? failed;

  Future<void> open() async {
    imageCache
      ..clear()
      ..clearLiveImages();
    await tester.runAsync(() async {
      FirstScreen.opening(_door, bundle: _bundle, devicePixelRatio: () => 1)
          .then(
            (_) {},
            onError: (Object error) {
              failed = error;
            },
          )
          .whenComplete(() => gone = true)
          .ignore();
    });
    _frames = DrawnFrames.held(tester);
  }

  /// 01, or the opening wait: the screens on the door's picture.
  Future<void> show({bool usable = false}) => _frames.listening(
    () => tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: DefaultAssetBundle(
          bundle: _bundle,
          child: Builder(
            builder: (context) {
              FirstScreen.shown(usable: usable);
              return ArtPicture(_door);
            },
          ),
        ),
      ),
    ),
  );

  Future<void> frames(int count) async {
    for (var i = 0; i < count; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
  }

  Future<void> drawn() async {
    _frames.tell();
    await frames(2);
  }
}

void main() {
  testWidgets('the mark goes when the picture is reported drawn, not when it '
      'is in', (tester) async {
    final opening = _Opening(tester);
    await opening.open();
    await opening.show();
    await opening.drawn();
    expect(opening.gone, isFalse, reason: 'the screen has no picture yet');

    opening.files.answer.complete();
    await opening.frames(30);
    expect(opening.gone, isFalse, reason: 'decoded, not yet reported drawn');
    await opening.drawn();
    expect(opening.gone, isTrue);
  });

  testWidgets('a lost picture costs the picture: the mark goes with the next '
      'frame drawn', (tester) async {
    final opening = _Opening(tester);
    await opening.open();
    ArtPicture.debugOnError = (_, _) {};
    addTearDown(() => ArtPicture.debugOnError = null);
    await opening.show();
    opening.files.answer.completeError(Exception('lost'));
    await opening.frames(5);
    await opening.drawn();
    expect(opening.gone, isTrue);
  });

  testWidgets('a screen that can be used without the picture (a table\'s, or '
      '"Try again") is never kept under the mark', (tester) async {
    final opening = _Opening(tester);
    await opening.open();
    await opening.show();
    await opening.drawn();
    await opening.show(usable: true);
    await opening.frames(2);
    expect(opening.failed, isNull);
    expect(opening.gone, isFalse, reason: 'that screen is not drawn yet');
    await opening.drawn();
    expect(opening.gone, isTrue, reason: 'the picture is still on its way');
  });

  testWidgets('the first touch on a screen takes the mark away, whatever is '
      'still to come', (tester) async {
    final opening = _Opening(tester);
    await opening.open();
    await tester.tapAt(const Offset(9, 9));
    await opening.frames(2);
    expect(opening.gone, isFalse, reason: 'no screen under it yet');

    await opening.show();
    await opening.frames(2);
    await tester.tapAt(const Offset(9, 9));
    await opening.frames(1);
    expect(opening.gone, isTrue);
  });

  testWidgets('so does the first key', (tester) async {
    final opening = _Opening(tester);
    await opening.open();
    await opening.show();
    await opening.frames(2);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await opening.frames(1);
    expect(opening.gone, isTrue);
  });

  testWidgets('a tab opened in the background: the mark goes once it is '
      'looked at', (tester) async {
    final opening = _Opening(tester);
    opening.files.answer.complete();
    await opening.open();
    await opening.show();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    expect(opening.gone, isFalse);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await opening.frames(30);
    await opening.drawn();
    expect(opening.gone, isTrue);
  });

  for (final usable in [false, true]) {
    testWidgets('an engine that never says what it has drawn: the mark still '
        'goes from ${usable ? 'a table\'s screen' : '01'}, after a count of '
        'frames', (tester) async {
      final opening = _Opening(tester);
      await opening.open();
      opening.files.answer.complete();
      await opening.show(usable: usable);
      await opening.frames(30);
      expect(opening.gone, isFalse, reason: 'the engine may still be drawing');

      for (var i = 0; i < 2 * framesForReport && !opening.gone; i++) {
        await tester.runAsync(() async {});
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(opening.gone, isTrue);
      expect(opening.failed, isNull);
    });
  }

  testWidgets('later screens say nothing to anyone', (tester) async {
    FirstScreen.shown(usable: true);
    final opening = _Opening(tester);
    opening.files.answer.complete();
    await opening.open();
    await opening.show();
    await opening.frames(30);
    await opening.drawn();
    expect(opening.gone, isTrue);
    FirstScreen.shown(usable: true);
    expect(tester.binding.hasScheduledFrame, isFalse);
  });
}
