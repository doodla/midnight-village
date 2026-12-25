import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/board/board_card.dart';
import 'package:midnight_village/design_system/board/board_ground.dart';
import 'package:midnight_village/design_system/board/board_hour.dart';
import 'package:midnight_village/design_system/board/board_places.dart';
import 'package:midnight_village/design_system/board/bold_night.dart';

import '../../helpers/sheet/sheet_data.dart';
import 'bold_harness.dart';

class FlakyBundle extends CachingAssetBundle {
  FlakyBundle(this.what, this.failures);
  final String what;
  int failures;
  int asked = 0;

  void _maybeLose(String key) {
    if (!key.contains(what)) return;
    asked++;
    if (failures-- > 0) throw FlutterError('lost: $key');
  }

  @override
  Future<ByteData> load(String key) async {
    _maybeLose(key);
    return rootBundle.load(key);
  }

  @override
  Future<ui.ImmutableBuffer> loadBuffer(String key) async {
    _maybeLose(key);
    return rootBundle.loadBuffer(key);
  }
}

Map<String, dynamic> _seer() => tenLong(recordedMe('me_choose_prompt_seer'));

Offstage _off(WidgetTester tester) => tester.widget<Offstage>(
  find
      .descendant(
        of: find.byType(BoldNight),
        matching: find.byType(Offstage, skipOffstage: false),
        skipOffstage: false,
      )
      .first,
);

void main() {
  for (final what in ['front_80x100', '/night_411', '/dusk_411', 'title_']) {
    testWidgets('A one lost request: $what', (tester) async {
      final board = BoldHarness(_seer());
      final bundle = FlakyBundle(what, 1);
      tester.view.physicalSize = const Size(411, 915);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      Widget w() => DefaultAssetBundle(bundle: bundle, child: board.build());
      await tester.pumpWidget(w());
      for (var i = 0; i < 6; i++) {
        await board.unpack(tester);
        await board.settle(tester);
        await tester.pumpWidget(w());
      }
      final raws = tester.widgetList<RawImage>(
        find.byType(RawImage, skipOffstage: false),
      );
      debugPrint(
        'A $what asked=${bundle.asked} boardHidden=${_off(tester).offstage} '
        'nullImages=${raws.where((r) => r.image == null).length}/${raws.length} '
        'stills=${board.stills} ex=${tester.takeException()}',
      );
    });
  }

  testWidgets('B gone before its pictures are in', (tester) async {
    final board = BoldHarness(_seer());
    await tester.pumpWidget(board.build());
    await tester.pumpWidget(const SizedBox());
    debugPrint('B ex=${tester.takeException()}');
  });

  testWidgets('C same table, parent rebuilt', (tester) async {
    final board = BoldHarness(_seer(), hour: BoardHour.night);
    await board.pump(tester);
    final a = tester.widget<BoardGround>(find.byType(BoardGround)).places;
    await tester.pumpWidget(board.build());
    final b = tester.widget<BoardGround>(find.byType(BoardGround)).places;
    debugPrint('C places kept=${identical(a, b)}');
  });

  testWidgets('D title paper at the reveal', (tester) async {
    final board = BoldHarness(_seer());
    tester.view.physicalSize = const Size(411, 915);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(board.build());
    State? last;
    for (var i = 0; i < 60; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 16));
      final t = find.byType(PieceAsset, skipOffstage: false);
      final s = tester.state(t);
      final img = tester
          .widget<RawImage>(
            find.descendant(
              of: t,
              matching: find.byType(RawImage, skipOffstage: false),
              skipOffstage: false,
            ),
          )
          .image;
      final hidden = _off(tester).offstage;
      debugPrint(
        'D frame $i hidden=$hidden newTitleState=${!identical(s, last)} '
        'titlePaper=${img != null}',
      );
      last = s;
      if (!hidden && img != null) break;
    }
    await board.settle(tester);
  });

  testWidgets('E the own card, every recorded night', (tester) async {
    final files =
        Directory('../contract_samples/http/game')
            .listSync()
            .whereType<File>()
            .map((f) => f.path)
            .where((p) => RegExp(r'/me_.*\.json$').hasMatch(p))
            .toList()
          ..sort();
    for (final (size, scale) in const [
      (Size(411, 915), 1.0),
      (Size(360, 640), 1.0),
      (Size(360, 640), 2.0),
    ]) {
      for (final file in files) {
        final name = file.split('/').last.replaceAll('.json', '');
        Map<String, dynamic> me;
        try {
          me = recordedMe(name);
          if (!jsonEncode(me).contains('action_prompt')) continue;
          final board = BoldHarness(
            me,
            hour: BoardHour.night,
            textScale: scale,
          );
          board.build();
          await board.pump(tester, size: size);
        } catch (e) {
          debugPrint('E skip $name $e'.split('\n').first);
          tester.takeException();
          continue;
        }
        final own = find.byKey(BoldNight.ownKey);
        if (own.evaluate().isEmpty) {
          debugPrint('E no own $name');
          continue;
        }
        final finger = await tester.startGesture(tester.getCenter(own));
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pump(HandCard.way);
        await tester.pump(const Duration(milliseconds: 50));
        final front = find.byType(CardFront);
        if (front.evaluate().isEmpty) debugPrint('E no front $name');
        if (front.evaluate().isNotEmpty) {
          final text = find.descendant(
            of: front,
            matching: find.byType(RichText),
          );
          final box = tester.renderObject<RenderParagraph>(text.first);
          final fit = tester.renderObject<RenderBox>(
            find.descendant(of: front, matching: find.byType(FittedBox)),
          );
          final shrink = tester.getRect(text.first).width / box.size.width;
          double? body;
          box.text.visitChildren((span) {
            if (span is TextSpan && (span.text?.startsWith('\n') ?? false)) {
              body = span.style?.fontSize;
            }
            return true;
          });
          if (body != null) {
            debugPrint(
              'E ${size.width.round()}x${size.height.round()} x$scale $name '
              'body=${(body! * scale * shrink).toStringAsFixed(1)} '
              'shrink=${shrink.toStringAsFixed(2)} fit=${fit.size.height.round()}',
            );
          }
        }
        await finger.up();
        await tester.pump(const Duration(seconds: 1));
        await tester.pumpWidget(const SizedBox());
        tester.takeException();
      }
    }
  });

  test('F name sizes', () {
    for (final size in const [
      Size(411, 915),
      Size(390, 844),
      Size(360, 640),
      Size(320, 568),
    ]) {
      for (final scale in [1.0, 2.0]) {
        for (final n in [3, 5, 7, 10]) {
          final p = BoardPlaces(size: size, friends: n, textScale: scale);
          debugPrint(
            'F ${size.width.round()}x${size.height.round()} x$scale n=$n '
            'name=${p.nameSize.toStringAsFixed(1)} lines=${p.nameLines}',
          );
        }
      }
    }
  });
}
