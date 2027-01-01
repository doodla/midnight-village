import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/audio/audio_backend.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/feel/sounds.dart';
import 'package:midnight_village/design_system/perf/control_kind.dart';
import 'package:midnight_village/design_system/primitives/countdown.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/night/night_story_view.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/primitives/sealed_note.dart';
import 'package:midnight_village/design_system/primitives/sound_board.dart';
import 'package:midnight_village/design_system/primitives/sound_shapes.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/domain/game_me.dart';
import 'package:midnight_village/features/game/domain/screen_table.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/audio/fake_audio_backend.dart';
import '../../../helpers/component_sheet.dart' show learnedOverrides;
import '../../../helpers/finger.dart';
import '../../../helpers/pump_skinned.dart';
import '../../../helpers/sheet/sheet_data.dart' as sheet;
import '../../../helpers/shell_setup.dart';

// 08's soundboard under a finger: the horn opens it, a picture sounds as the
// finger lands, and a touch elsewhere closes it without being lost.

final _horn = find.byType(SoundHorn);
final _keys = find.byType(SoundKey);

String _file(Sfx sound) => 'assets/sounds/board/${sound.name}.ogg';

Future<FakeAudioBackend> _sound() async {
  // ignore: invalid_use_of_visible_for_testing_member
  SharedPreferences.setMockInitialValues({});
  Sounds.reset();
  addTearDown(Sounds.reset);
  final backend = FakeAudioBackend()..resumeNeedsGesture = false;
  await Sounds.startWith(
    Sounds.catalogue,
    () => backend,
    watchLifecycle: false,
  );
  return backend;
}

Future<void> _show(
  WidgetTester tester, {
  VoidCallback? onReady,
  Set<Cue>? learned,
}) => pumpSkinned(
  tester,
  ProviderScope(
    overrides: learnedOverrides(learned ?? {...Cue.values}),
    child: TalkView(
      me: GameMe.fromJson(
        sheet.tenLong(sheet.recordedMe('me_discussion_choose_drunk')),
      ),
      clock: Countdown.held(192),
      onReady: onReady ?? () {},
    ),
  ),
);

Future<(FakeAudioBackend, List<int>)> _pump(
  WidgetTester tester, {
  Size size = const Size(360, 640),
  Set<Cue>? learned,
}) async {
  final backend = await _sound();
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final ready = <int>[];
  await _show(tester, onReady: () => ready.add(1), learned: learned);
  await tester.pump();
  return (backend, ready);
}

/// The talk is left, and the output has gone to sleep.
Future<void> _leave(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 5));
}

void main() {
  testWidgets('the horn opens the strip over the button, on the page, every '
      'picture a finger wide; the horn closes it', (tester) async {
    final (backend, _) = await _pump(tester);
    expect(_keys, findsNothing);
    expect(backend.decodes, isEmpty);
    await pressLikeAFinger(tester, _horn);
    await tester.pump();
    expect(_keys, findsNWidgets(Sounds.board.length));
    final button = tester.getRect(find.byType(PrimaryButton));
    final page = Offset.zero & const Size(360, 640);
    expect(
      tester.getRect(_horn).left - button.right,
      greaterThanOrEqualTo(12),
      reason: 'a thumb that misses one does not land on the other',
    );
    for (final key in _keys.evaluate()) {
      final box = tester.getRect(find.byWidget(key.widget));
      expect(box.shortestSide, greaterThanOrEqualTo(48));
      expect(box.bottom, lessThanOrEqualTo(button.top));
      expect(page.expandToInclude(box), page);
    }
    await pressLikeAFinger(tester, _horn);
    await tester.pump();
    expect(_keys, findsNothing);
    await _leave(tester);
  });

  testWidgets('a picture sounds on the finger\'s way down and the strip stays '
      'open; a touch on Ready closes it and is not lost', (tester) async {
    final (backend, ready) = await _pump(tester);
    await pressLikeAFinger(tester, _horn);
    await tester.pump();
    final finger = await tester.startGesture(tester.getCenter(_keys.last));
    expect(backend.on, [_file(Sounds.board.last)]);
    await tester.pump(fingerFrame);
    await finger.up();
    await tester.pump();
    await pressLikeAFinger(tester, _keys.first);
    expect(backend.on, [_file(Sounds.board.first)]);
    expect(_keys, findsWidgets);
    expect(ready, isEmpty);

    await pressLikeAFinger(tester, find.byType(PrimaryButton));
    await tester.pump();
    expect(_keys, findsNothing);
    expect(ready, hasLength(1));
    await _leave(tester);
  });

  testWidgets('every landing sounds: thumbs drumming on one picture, two '
      'fingers on two', (tester) async {
    final (backend, _) = await _pump(tester);
    await pressLikeAFinger(tester, _horn);
    await tester.pump();
    final one = tester.getCenter(_keys.first);
    final left = await tester.startGesture(one, pointer: 11);
    await tester.pump(fingerFrame);
    final right = await tester.startGesture(one, pointer: 12);
    expect(backend.shots, hasLength(2));
    await tester.pump(fingerFrame);
    await left.up();
    final again = await tester.startGesture(one, pointer: 13);
    expect(backend.shots, hasLength(3), reason: 'one finger is still down');
    await right.up();
    final other = await tester.startGesture(
      tester.getCenter(_keys.last),
      pointer: 14,
    );
    expect(backend.shots, hasLength(4));
    expect(backend.on, [_file(Sounds.board.last)]);
    await tester.pump(fingerFrame);
    await again.up();
    await other.up();
    await _leave(tester);
  });

  testWidgets('a screen reader opens it and plays by name', (tester) async {
    final semantics = tester.ensureSemantics();
    final (backend, _) = await _pump(tester);
    tester.semantics.tap(find.semantics.byLabel(SpokenCopy.sounds));
    await tester.pump();
    tester.semantics.tap(
      find.semantics.byLabel(soundNames[Sounds.board.last.name]!),
    );
    expect(backend.on, [_file(Sounds.board.last)]);
    semantics.dispose();
    await _leave(tester);
  });

  testWidgets('no horn where this phone\'s sound is off; an open strip goes '
      'with it', (tester) async {
    await _pump(tester);
    await pressLikeAFinger(tester, _horn);
    await tester.pump();
    Sounds.turn(on: false);
    await tester.pump();
    expect(_keys, findsNothing);
    expect(find.bySemanticsLabel(SpokenCopy.sounds), findsNothing);
    Sounds.turn(on: true);
    await tester.pump();
    expect(find.bySemanticsLabel(SpokenCopy.sounds), findsOneWidget);
    expect(_keys, findsNothing);
    await _leave(tester);
  });

  testWidgets('no horn where the platform has no sound', (tester) async {
    Sounds.available = false;
    addTearDown(() => Sounds.available = true);
    await _pump(tester);
    expect(find.byType(SoundHorn), findsNothing);
  });

  testWidgets('the talk over, its sound is cut', (tester) async {
    final (backend, _) = await _pump(tester);
    await pressLikeAFinger(tester, _horn);
    await tester.pump();
    await pressLikeAFinger(tester, _keys.first);
    expect(backend.on, hasLength(1));
    await _leave(tester);
    expect(backend.on, isEmpty);
    expect(backend.current, AudioState.suspended);
  });

  testWidgets('the horn swings once until this phone has opened it, and then '
      'never again', (tester) async {
    double lean() {
      final picture = tester.renderObject(
        find.descendant(of: _horn, matching: find.byType(Image)),
      );
      return picture.getTransformTo(tester.renderObject(_horn)).entry(1, 0);
    }

    Future<bool> swings() async {
      expect(lean(), 0);
      await tester.pump(Motion.dawn);
      await tester.pump();
      await tester.pump(Motion.beat * 0.25);
      final swung = lean() != 0;
      await tester.pump(Motion.beat);
      await tester.pump();
      expect(lean(), closeTo(0, 1e-9));
      expect(tester.binding.hasScheduledFrame, isFalse, reason: 'at rest');
      return swung;
    }

    await _pump(tester, learned: {...Cue.values}..remove(Cue.horn));
    expect(await swings(), isTrue);
    await pressLikeAFinger(tester, _horn);
    await tester.pump();
    final phone = ProviderScope.containerOf(tester.element(_horn));
    expect(phone.read(learnedCuesProvider), contains(Cue.horn));
    await _leave(tester);
    await _pump(tester);
    expect(await swings(), isFalse);
    await _leave(tester);
  });

  testWidgets('a tap is counted as the picture it was on', (tester) async {
    await _pump(tester);
    String? at(Finder f) => controlAt(tester.getCenter(f), tester.view.viewId);
    expect(at(_horn), 'horn');
    await pressLikeAFinger(tester, _horn);
    await tester.pump();
    expect(
      [for (var i = 0; i < Sounds.board.length; i++) at(_keys.at(i))],
      [for (final sound in Sounds.board) 'sound_${sound.name}'],
    );
    await _leave(tester);
  });

  testWidgets('open, the strip lies on the button and is still: nothing is '
      'laid out again', (tester) async {
    final semantics = tester.ensureSemantics();
    await _pump(tester);
    await pressLikeAFinger(tester, _horn);
    await tester.pump(Motion.settle);
    await tester.pump(Motion.settle);
    expect(tester.binding.hasScheduledFrame, isFalse);
    expect(tester.binding.transientCallbackCount, 0);
    void onTheButton() => expect(
      tester.getTopLeft(find.byType(PrimaryButton)).dy -
          tester.getBottomLeft(_keys.last).dy,
      inInclusiveRange(Space.sm, Space.xl),
    );
    onTheButton();

    // Only the height changes (the browser takes its bar away): it follows,
    // and is still again.
    tester.view.physicalSize = const Size(360, 780);
    await tester.pump();
    await tester.pump();
    onTheButton();
    final said = find.semantics
        .byLabel(soundNames[Sounds.board.last.name]!)
        .evaluate()
        .single;
    var place = said.rect;
    for (SemanticsNode? n = said; n != null; n = n.parent) {
      if (n.transform case final t?) {
        place = MatrixUtils.transformRect(t, place);
      }
    }
    expect(
      (place.center / tester.view.devicePixelRatio -
              tester.getCenter(_keys.last))
          .distance,
      lessThan(1),
      reason: 'a screen reader finds it where it lies now',
    );
    await tester.pump(Motion.settle);
    await tester.pump(Motion.settle);
    expect(tester.binding.transientCallbackCount, 0);
    semantics.dispose();
    await _leave(tester);
  });

  testWidgets('a hold on what shows of My night closes the strip and shows the '
      'night, in one go', (tester) async {
    await _pump(tester, size: const Size(411, 914));
    await pressLikeAFinger(tester, _horn);
    await tester.pump();
    final note = tester.getRect(find.byType(SealedNote));
    final strip = tester.getRect(_keys.first).top - 12;
    expect(note.top, lessThan(strip - 6), reason: 'some of it shows');
    final finger = await tester.startGesture(
      Offset(note.center.dx, (note.top + strip) / 2),
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(_keys, findsNothing);
    expect(find.byType(NightStoryView), findsOneWidget);
    await finger.up();
    await _leave(tester);
  });

  testWidgets('a sound struck as the talk ends is cut when the vote opens', (
    tester,
  ) async {
    final backend = await _sound();
    final phone = await ShellSetup.pump(
      tester,
      recordedMe('me_talk_ready'),
      before: (s) => s.answerNightResultsSeen(),
    );
    await phone.settle(tester);
    await pressLikeAFinger(tester, _horn);
    await tester.pump();
    await pressLikeAFinger(tester, _keys.last);
    expect(backend.on, hasLength(1));
    final horn = tester.getCenter(_horn);
    phone
      ..answerMe(recordedMe('me_voting_unpicked'))
      ..resume();
    var frames = 0;
    while (phone.screenOn(tester) != AppScreen.vote) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(++frames, lessThan(200));
    }
    var late = 0;
    while (backend.on.isNotEmpty && late < 200) {
      await tester.pump(const Duration(milliseconds: 16));
      late++;
    }
    expect(late, lessThanOrEqualTo(2));
    expect(_keys, findsNothing);
    // The talk's own horn, while its screen still stands.
    expect(find.byType(TalkScreen), findsOneWidget);
    await tester.tapAt(horn);
    await tester.pump();
    expect(_keys, findsNothing);
    await phone.close(tester);
    await tester.pump(const Duration(seconds: 5));
  });
}
