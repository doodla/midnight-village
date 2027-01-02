import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/feel/card_flight.dart';
import 'package:midnight_village/design_system/feel/phase_change.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/night/night_board.dart';
import 'package:midnight_village/design_system/night/own_night_card.dart';
import 'package:midnight_village/design_system/primitives/face_down_card.dart';
import 'package:midnight_village/design_system/primitives/hold_to_reveal.dart';
import 'package:midnight_village/design_system/primitives/scene_switcher.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/domain/screen_table.dart';
import 'package:midnight_village/features/game/presentation/shell/table_changes.dart';
import 'package:midnight_village/features/game/presentation/shell/your_card_screen.dart';

import '../../../helpers/frame_pixels.dart';
import '../../../helpers/shell_setup.dart';

/// 04 under the night board ([TableChanges.nightFalls]): once the board has
/// faded in over it, 04 is no longer painted while its card still flies. It
/// never shows: each change is played twice, as it is and with 04 painted
/// under the board to the end, and every frame of the two is the same.
const _step = Duration(milliseconds: 30);
const _ms = Duration(milliseconds: 1);

Future<void> _loadPictures(WidgetTester tester) async {
  final images = [
    for (final element in find.byType(Image).evaluate())
      ((element.widget as Image).image, element),
  ];
  await tester.runAsync(
    () => Future.wait([
      for (final (provider, context) in images)
        precacheImage(provider, context),
    ]),
  );
  await tester.pump();
}

/// The fade the leaving screen is painted by, or null: no change is on.
RenderAnimatedOpacity? _leaving(WidgetTester tester) {
  final screens = find.byWidgetPredicate((w) => w is PartedScreen && w.leaving);
  if (screens.evaluate().isEmpty) return null;
  RenderObject? at = tester.renderObject(screens.first);
  while (at is! RenderAnimatedOpacity) {
    at = at!.parent;
  }
  return at;
}

/// How many pictures of the leaving screen are in the frame.
int _painted(WidgetTester tester) {
  int pictures(Layer? layer) {
    if (layer == null || !layer.attached) return 0;
    var count = layer is PictureLayer ? 1 : 0;
    if (layer is ContainerLayer) {
      for (var at = layer.firstChild; at != null; at = at.nextSibling) {
        count += pictures(at);
      }
    }
    return count;
  }

  final screen = _leaving(tester)?.child as RenderRepaintBoundary?;
  return pictures(screen?.debugLayer);
}

/// One change as it is drawn; [under]: with the leaving screen painted under
/// the other to the change's end.
class _Film {
  _Film(this.tester, {required this.under});

  final WidgetTester tester;
  final bool under;
  final frames = <FramePixels>[];

  Future<void> run(Duration length) async {
    for (var at = Duration.zero; at < length; at += _step) {
      await tester.pump(_step);
      await shoot();
    }
  }

  Future<void> shoot() async {
    if (under) _leaving(tester)?.opacity = kAlwaysCompleteAnimation;
    await tester.pump();
    frames.add(await FramePixels.of(tester));
  }
}

/// [play]ed twice: every frame is the same, and so is what it gives.
Future<void> _same<T>(
  WidgetTester tester,
  Future<T> Function(_Film film) play,
) async {
  final now = _Film(tester, under: false);
  final given = await play(now);
  final before = _Film(tester, under: true);
  expect(await play(before), given);
  expect(now.frames, hasLength(before.frames.length));
  for (final (i, frame) in now.frames.indexed) {
    final changed = frame.changedFrom(before.frames[i]);
    expect(changed, 0, reason: 'pixels of frame $i');
  }
}

Future<ShellSetup> _atCard(WidgetTester tester, {bool still = false}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final s = await ShellSetup.pump(
    tester,
    recordedMe('me_look_ready'),
    learned: Cue.values.toSet(),
    disableAnimations: still,
  );
  await s.settle(tester);
  await _loadPictures(tester);
  expect(find.byType(YourCardScreen), findsOneWidget);
  return s;
}

/// The night comes: pumped to the first frame of its change.
Future<void> _nightFalls(
  WidgetTester tester,
  ShellSetup s, [
  String night = 'me_choose_prompt_seer',
]) async {
  s
    ..answerMe(recordedMe(night))
    ..resume();
  for (var i = 0; i < 40 && find.byType(NightBoard).evaluate().isEmpty; i++) {
    await tester.pump(_ms * 5);
  }
  expect(find.byType(NightBoard), findsOneWidget);
  await tester.pump();
  await _loadPictures(tester);
}

void main() {
  testWidgets('04 is painted until the board covers it, and not after, '
      'while its card flies on', (tester) async {
    final s = await _atCard(tester);
    await _nightFalls(tester, s);
    await tester.pump(Motion.settle - _ms * 30);
    expect(_painted(tester), greaterThan(10), reason: 'the board still fades');
    await tester.pump(_ms * 35);
    expect(_painted(tester), 0);
    expect(find.byType(YourCardScreen), findsOneWidget);
    expect(find.byKey(CardFlight.flyingKey), findsOneWidget);
    await tester.pump(Motion.carry);
    await tester.pump();
    expect(find.byType(YourCardScreen), findsNothing);
    await s.close(tester);
  });

  group('every frame is as with 04 painted to the end', () {
    for (final night in [
      'me_choose_prompt_seer',
      'me_choose_prompt_villager',
    ]) {
      testWidgets('the card flies to its place: $night', (tester) async {
        await _same(tester, (film) async {
          final s = await _atCard(tester);
          await _nightFalls(tester, s, night);
          await film.run(Motion.carry + _step * 3);
          await s.close(tester);
        });
      });
    }

    testWidgets('reduce motion: a cut, with no screen leaving', (tester) async {
      await _same(tester, (film) async {
        final s = await _atCard(tester, still: true);
        await _nightFalls(tester, s);
        expect(_leaving(tester), isNull);
        await film.run(_step * 3);
        await s.close(tester);
      });
    });

    for (final at in [90, 300]) {
      testWidgets('a card tapped $at ms in is ticked', (tester) async {
        await _same(tester, (film) async {
          final s = await _atCard(tester);
          await _nightFalls(tester, s);
          await film.run(_ms * at);
          final card = find.byWidgetPredicate(
            (w) => w is FaceDownCard && w.onTap != null,
          );
          final finger = await tester.startGesture(
            tester.getCenter(card.first),
          );
          await film.run(_step * 3);
          expect(_leaving(tester), isNull, reason: 'the touch settles it');
          await finger.up();
          await film.run(_step * 10);
          final ticked = [
            for (final card in tester.widgetList<FaceDownCard>(card))
              card.selected,
          ];
          expect(ticked.where((on) => on), hasLength(1));
          await s.close(tester);
          return ticked.indexOf(true);
        });
      });

      testWidgets('the dawn comes $at ms in', (tester) async {
        await _same(tester, (film) async {
          final s = await _atCard(tester);
          await _nightFalls(tester, s);
          await film.run(_ms * at);
          s
            ..answerMe(recordedMe('me_discussion_choose_seer'))
            ..resume();
          await film.run(_step * 14);
          expect(find.byType(YourCardScreen), findsNothing);
          await s.close(tester);
        });
      });
    }

    testWidgets('04\'s card held as the night falls, let go after', (
      tester,
    ) async {
      await _same(tester, (film) async {
        final s = await _atCard(tester);
        final finger = await tester.startGesture(
          tester.getCenter(find.byType(HoldToReveal)),
        );
        await film.run(_step * 20);
        await _nightFalls(tester, s);
        await film.run(_ms * 330);
        await finger.up();
        await film.run(_step * 10);
        await s.close(tester);
      });
    });

    testWidgets('the night\'s own card held before it has landed', (
      tester,
    ) async {
      await _same(tester, (film) async {
        final s = await _atCard(tester);
        await _nightFalls(tester, s);
        await film.run(_ms * 300);
        final finger = await tester.startGesture(
          tester.getCenter(find.byType(OwnNightCard)),
        );
        await film.run(_step * 20);
        await finger.up();
        await film.run(_step * 10);
        await s.close(tester);
      });
    });

    for (final at in [90, 300]) {
      testWidgets('the change turned back $at ms in', (tester) async {
        await _same(tester, (film) async {
          await tester.pumpWidget(_twoScreens(AppScreen.yourCard));
          await tester.pumpWidget(_twoScreens(AppScreen.nightBoard));
          await tester.pump();
          await film.run(_ms * at);
          expect(_painted(tester) > 0, at < 260 || film.under);
          await tester.pumpWidget(_twoScreens(AppScreen.yourCard));
          await film.shoot();
          await tester.pump(_ms * (at > 260 ? at - 200 : 10));
          await film.shoot();
          expect(_painted(tester), greaterThan(0), reason: '04 is back');
          await film.run(Motion.carry);
          expect(_leaving(tester), isNull);
          expect(find.byKey(const Key('night')), findsNothing);
          await tester.pumpWidget(const SizedBox());
        });
      });
    }
  });
}

/// The switcher and the flight as the shell has them, for a change the server
/// takes back.
Widget _twoScreens(AppScreen stage) {
  final night = stage == AppScreen.nightBoard;
  return Directionality(
    textDirection: TextDirection.ltr,
    child: MediaQuery(
      data: const MediaQueryData(size: Size(390, 844)),
      child: Overlay.wrap(
        child: CardFlight<AppScreen>(
          stage: stage,
          changeBetween: TableChanges.between,
          child: SceneSwitcher<AppScreen>(
            stage: stage,
            changeBetween: TableChanges.between,
            child: night ? _night : _card,
          ),
        ),
      ),
    ),
  );
}

const _red = ColoredBox(color: Color(0xFFB03030));

const _card = ColoredBox(
  key: Key('card'),
  color: Color(0xFFE8DCC0),
  child: Center(
    child: CardFlightFrom(
      tag: CardFlightTag.own,
      child: SizedBox(width: 200, height: 300, child: _red),
    ),
  ),
);

final _night = ColoredBox(
  key: const Key('night'),
  color: const Color(0xFF203050),
  child: Align(
    alignment: Alignment.bottomCenter,
    child: CardFlightTo(
      tag: CardFlightTag.own,
      flying: (_) => _red,
      child: const SizedBox(width: 60, height: 90, child: _red),
    ),
  ),
);
