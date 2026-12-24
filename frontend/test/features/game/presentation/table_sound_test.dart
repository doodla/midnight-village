import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/audio/sound_set.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/feel/sounds.dart';
import 'package:midnight_village/design_system/skin/ground.dart';
import 'package:midnight_village/design_system/skin/ground_scope.dart';
import 'package:midnight_village/design_system/skin/skin_theme.dart';
import 'package:midnight_village/features/game/domain/screen_table.dart';
import 'package:midnight_village/features/game/presentation/shell/table_sound.dart';
import 'package:midnight_village/features/game/presentation/table_screen.dart';
import 'package:midnight_village/features/lobby/domain/where_am_i.dart';
import 'package:midnight_village/features/lobby/presentation/table_sound_switch.dart';
import 'package:midnight_village/features/lobby/presentation/where_am_i_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/audio/fake_audio_backend.dart';
import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/contract/server_json.dart';
import '../../../helpers/finger.dart';
import '../../../helpers/mock_http_client.dart';
import '../../../helpers/pump_skinned.dart';
import '../../../helpers/table_setup.dart';

// The table's music over the fake backend: which phone plays, from when, and
// that it follows the stage the server names.

const _tune = SoundSet(
  theme: {
    ThemeVariant.table: SoundFile(['assets/sounds/n.ogg']),
  },
);

Future<FakeAudioBackend> _sound(WidgetTester tester) async {
  imageCache.clear();
  final backend = FakeAudioBackend()..activated = false;
  // ignore: invalid_use_of_visible_for_testing_member
  SharedPreferences.setMockInitialValues({});
  Sounds.reset();
  addTearDown(Sounds.reset);
  await Sounds.startWith(_tune, () => backend, watchLifecycle: false);
  return backend;
}

class _Stage extends Notifier<AppScreen?> {
  @override
  AppScreen? build() => AppScreen.table;

  void at(AppScreen? screen) => state = screen;
}

final _stage = NotifierProvider<_Stage, AppScreen?>(_Stage.new);

/// [TableSound] alone, on a phone the server puts at [_stage].
Future<_Stage> _pumpStage(
  WidgetTester tester, {
  Future<MyTable?> Function()? table,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        myTableProvider.overrideWith((ref) => table?.call()),
        tableScreenProvider.overrideWith(
          (ref) => switch (ref.watch(_stage)) {
            final screen? => AsyncData(TableScreen(screen)),
            null => const AsyncLoading(),
          },
        ),
      ],
      child: const TableSound(child: SizedBox.expand()),
    ),
  );
  Sounds.opened('K7QX4M');
  final element = tester.element(find.byType(SizedBox));
  // The table's code comes from its own read (none here): said by hand.
  final container = ProviderScope.containerOf(element);
  return container.read(_stage.notifier);
}

void main() {
  testWidgets('the phone that opens a table plays its tune, once the screen '
      'has been at rest; leaving the table ends it', (tester) async {
    final backend = await _sound(tester);
    final setup = await TableSetup.pump(tester, realAuth: true);
    final table = v2Lobby('created_with_defaults', rename: {'Ana': 'Bob'});
    setup.http
      ..answer(
        'POST',
        '/auth/guest/',
        withValues(ContractSamples.map('http/auth/guest_created'), {
          'user': {'id': memberId(table, 'Bob'), 'display_name': 'Bob'},
        }),
        status: 201,
      )
      ..answerEach(
        method: 'POST',
        path: '/lobbies/',
        answer: (_) => setup.sitAt(table, 'Bob'),
      )
      ..answer('POST', '/lobbies/', table, status: 201);
    await tester.enterText(find.byType(EditableText).first, 'Bob');
    await tester.pump();
    final start = find.text(JoinCopy.startTable).last;
    await tester.ensureVisible(start);
    await pressLikeAFinger(tester, start);
    backend.touch();
    await setup.settle(tester);
    expect(find.byType(TableSound), findsOneWidget);
    expect(Sounds.on.value, isTrue);
    expect(backend.fetches, isEmpty, reason: 'not beside the arriving screen');

    // A picture still on its way (one never lands in a test) puts it off.
    expect(imageCache.pendingImageCount, greaterThan(0));
    await tester.pump(TableSound.quiet);
    expect(backend.fetches, isEmpty);
    imageCache.clear();
    await tester.pump(TableSound.quiet);
    await tester.pump(TableSound.quiet);
    expect(backend.loops.single.variant, ThemeVariant.table);
    await setup.close(tester);
    expect(backend.loops.single.fadedAt, isNotNull);
  });

  testWidgets('a phone that joined is silent and asks for nothing', (
    tester,
  ) async {
    final backend = await _sound(tester);
    final setup = await TableSetup.pump(
      tester,
      lobby: v2Lobby('detail_auto_deck_5'),
      viewer: 'Ben',
    );
    imageCache.clear();
    await tester.pump(TableSound.quiet);
    await tester.pump(TableSound.quiet);
    expect(Sounds.wanted, ThemeVariant.table, reason: 'the moment came');
    expect(Sounds.on.value, isFalse);
    expect(backend.fetches, isEmpty);
    await setup.close(tester);
  });

  testWidgets('a touch puts the tune off; the stage the server names ends it '
      'and brings it back at once', (tester) async {
    final asked = <ThemeVariant?>[];
    final backend = await _sound(tester);
    final stage = await _pumpStage(tester);
    // On at no table: only what is asked for is looked at here.
    for (var i = 0; i < 4; i++) {
      await tester.pump(TableSound.quiet * 0.7);
      await tester.tapAt(const Offset(50, 50));
      asked.add(Sounds.wanted);
    }
    expect(asked, everyElement(isNull));
    await tester.pump(TableSound.quiet);
    expect(Sounds.wanted, ThemeVariant.table);
    for (final screen in AppScreen.values) {
      stage.at(screen);
      await tester.pump();
      await tester.pump(TableSound.quiet);
      expect(Sounds.wanted, switch (screen) {
        AppScreen.table || AppScreen.deck => ThemeVariant.table,
        AppScreen.yourCard || AppScreen.nightBoard => ThemeVariant.night,
        AppScreen.talk => ThemeVariant.dawn,
        _ => null,
      }, reason: '$screen');
    }
    expect(backend.opens, 0);
  });

  testWidgets('the night is one piece through every window; the talk brings '
      'the light back, then has its quiet', (tester) async {
    await _sound(tester);
    final stage = await _pumpStage(tester);
    await tester.pump(TableSound.quiet);
    stage.at(AppScreen.yourCard);
    await tester.pump();
    expect(Sounds.wanted, ThemeVariant.night, reason: 'with the light');
    for (final screen in [
      AppScreen.nightBoard,
      AppScreen.yourCard,
      AppScreen.nightBoard,
    ]) {
      stage.at(screen);
      await tester.pump();
      expect(Sounds.wanted, ThemeVariant.night);
    }
    stage.at(AppScreen.talk);
    await tester.pump();
    expect(Sounds.wanted, ThemeVariant.dawn);
    await tester.pump(TableSound.dawn);
    expect(Sounds.wanted, isNull);
    await tester.pump(TableSound.dawn);
    expect(Sounds.wanted, isNull);
  });

  testWidgets('a phone opened in the talk hears nothing; put away at the dawn, '
      'it does not hear it again', (tester) async {
    await _sound(tester);
    final stage = await _pumpStage(tester);
    stage.at(AppScreen.talk);
    await tester.pump();
    await tester.pump(TableSound.quiet);
    expect(Sounds.wanted, isNull);

    stage.at(AppScreen.nightBoard);
    await tester.pump();
    await tester.pump(TableSound.quiet);
    expect(Sounds.wanted, ThemeVariant.night);
    stage.at(AppScreen.talk);
    await tester.pump();
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pump(TableSound.quiet);
    expect(Sounds.wanted, isNull);
  });

  testWidgets('a finger held still is no quiet moment', (tester) async {
    await _sound(tester);
    await _pumpStage(tester);
    final finger = await tester.startGesture(const Offset(50, 50));
    await tester.pump(TableSound.quiet * 3);
    expect(Sounds.wanted, isNull);
    await finger.up();
    await tester.pump(TableSound.quiet);
    expect(Sounds.wanted, ThemeVariant.table);
  });

  testWidgets('a phone put away gives the tune up, and has it back only once '
      'the server has said where the table is', (tester) async {
    await _sound(tester);
    var table = Completer<MyTable?>();
    await _pumpStage(tester, table: () => table.future);
    await tester.pump(TableSound.quiet);
    expect(Sounds.wanted, isNull, reason: 'the server has not answered');
    table.complete(null);
    await tester.pump();
    await tester.pump(TableSound.quiet);
    expect(Sounds.wanted, ThemeVariant.table);

    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    expect(Sounds.wanted, isNull);
    await tester.pump(TableSound.quiet);
    expect(Sounds.wanted, isNull, reason: 'still away');
    // The focus goes only after the page was hidden: still away.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump(TableSound.quiet);
    expect(Sounds.wanted, isNull, reason: 'hidden, then out of focus');
    table = Completer();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    ProviderScope.containerOf(
      tester.element(find.byType(SizedBox)),
    ).invalidate(myTableProvider);
    await tester.pump(TableSound.quiet * 3);
    expect(Sounds.wanted, isNull, reason: 'asked again, not answered');
    table.complete(null);
    await tester.pump();
    await tester.pump(TableSound.quiet);
    expect(Sounds.wanted, ThemeVariant.table);
  });

  testWidgets('02 has the switch only where the platform can sound', (
    tester,
  ) async {
    addTearDown(() => Sounds.available = true);
    await _sound(tester);
    for (final can in [true, false]) {
      Sounds.available = can;
      final setup = await TableSetup.pump(
        tester,
        lobby: v2Lobby('detail_auto_deck_5'),
        viewer: 'Ben',
      );
      expect(
        find.byType(TableSoundSwitch),
        can ? findsOneWidget : findsNothing,
      );
      await setup.close(tester);
    }
  });

  testWidgets('the switch shows whether this phone sounds, and a tap turns '
      'it on and off', (tester) async {
    await _sound(tester);
    final semantics = tester.ensureSemantics();
    Sounds.claimTheme().at('K7QX4M');
    await tester.pumpWidget(
      MaterialApp(
        theme: skinTheme(skinsUnderTest.values.first),
        home: const GroundScope(
          ground: GroundKind.night,
          child: Center(child: TableSoundSwitch()),
        ),
      ),
    );
    final control = find.byType(TableSoundSwitch);
    expect(tester.getSize(control), const Size.square(48));
    for (final on in [false, true, false, true]) {
      expect(
        tester.getSemantics(control),
        isSemantics(label: 'Sound', isToggled: on, hasTapAction: true),
      );
      expect(Sounds.on.value, on);
      await pressLikeAFinger(tester, control);
      await tester.pumpAndSettle();
    }
    semantics.dispose();
  });
}
