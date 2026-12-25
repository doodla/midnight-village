import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/core/audio/sound_set.dart';
import 'package:midnight_village/core/healing/healing.dart';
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
import '../../../helpers/live_game_setup.dart';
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

Future<FakeAudioBackend> _sound(
  WidgetTester tester, {
  SoundSet set = _tune,
  bool reloaded = false,
}) async {
  imageCache.clear();
  // Chrome: once the page has been touched, a stopped output runs when asked.
  final backend = FakeAudioBackend()
    ..activated = false
    ..resumeNeedsGesture = false;
  // ignore: invalid_use_of_visible_for_testing_member
  if (!reloaded) SharedPreferences.setMockInitialValues({});
  Sounds.reset();
  addTearDown(Sounds.reset);
  await Sounds.startWith(set, () => backend, watchLifecycle: false);
  return backend;
}

class _Stage extends Notifier<TableScreen> {
  @override
  TableScreen build() => const TableScreen(AppScreen.table);

  void at(AppScreen screen, {bool known = true}) =>
      state = TableScreen(screen, stageKnown: known);
}

final _stage = NotifierProvider<_Stage, TableScreen>(_Stage.new);

/// [TableSound] alone, on a phone the server puts at [_stage].
Future<_Stage> _pumpStage(
  WidgetTester tester, {
  Future<MyTable?> Function()? table,
  bool opened = true,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        myTableProvider.overrideWith((ref) => table?.call()),
        tableScreenProvider.overrideWith((ref) => AsyncData(ref.watch(_stage))),
      ],
      child: const TableSound(child: SizedBox.expand()),
    ),
  );
  if (opened) Sounds.opened('K7QX4M');
  final element = tester.element(find.byType(SizedBox));
  // The table's code comes from its own read (none here): said by hand.
  final container = ProviderScope.containerOf(element);
  return container.read(_stage.notifier);
}

const _file = 'assets/sounds/n.ogg';

/// [_pumpStage] with the game's own tune, at a table this phone [opened]; the
/// page [reloaded]: with what the phone remembered.
Future<(FakeAudioBackend, _Stage)> _playing(
  WidgetTester tester, {
  bool opened = true,
  bool touched = true,
  bool reloaded = false,
}) async {
  final backend = await _sound(
    tester,
    set: Sounds.catalogue,
    reloaded: reloaded,
  );
  final stage = await _pumpStage(
    tester,
    opened: opened,
    table: () async =>
        MyTable.parse(ContractSamples.map('http/lobby/my_table_waiting')),
  );
  if (touched) backend.touch();
  await tester.pump();
  await tester.pump(TableSound.quiet);
  await tester.pump(TableSound.quiet);
  addTearDown(() => tester.pumpWidget(const SizedBox()));
  return (backend, stage);
}

/// [TableSound] in a real talk that ends in `left`, by the server's clock, on
/// a phone that `held` the tune through the night before it. With `late`, no
/// read of the game has answered yet (that is what it will say, and when):
/// views come over the socket alone, which does not tell the time.
class _Talk {
  _Talk._(this.tester, this.backend);

  static Future<_Talk> pump(
    WidgetTester tester, {
    required Duration? left,
    bool opened = true,
    bool held = true,
    ({Map<String, dynamic> me, DateTime now})? late,
  }) async {
    final talk = _Talk._(tester, await _sound(tester, set: Sounds.catalogue));
    if (opened) Sounds.opened(_at(null)['lobby_code'] as String);
    talk.backend.touch();
    final began = tester.binding.clock.now();
    Duration awake() => tester.binding.clock.now().difference(began);
    talk._now = () => sampleClockStart.add(awake() + talk.slept);
    talk.setup = LiveGameSetup.create(
      _at(
        sampleClockStart.add(const Duration(hours: 1)),
        me: held ? _night : _talk,
      ),
      clock: talk._now,
      stopwatch: awake,
      timing: const HealTiming(),
    );
    addTearDown(talk.setup.dispose);
    if (late != null) {
      talk.setup.answerMe(late.me, now: serverNow(late.now), table: false);
      talk.reads = talk.setup.http.hold(
        method: 'GET',
        path: '/onuw/games/${talk.setup.gameId}/me/',
      );
    }
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: talk.setup.container,
        child: const TableSound(child: SizedBox.expand()),
      ),
    );
    addTearDown(() => tester.pumpWidget(const SizedBox()));
    if (late != null) {
      await tester.pump();
      final night = _at(
        sampleClockStart.add(const Duration(hours: 1)),
        me: _night,
      );
      talk.setup.ws.addServerEvent(jsonEncode({'type': 'me', 'me': night}));
    }
    for (var i = 0; i < 3; i++) {
      await tester.pump(TableSound.quiet);
    }
    if (late != null) return talk;
    await talk.endsIn(left);
    return talk;
  }

  static Map<String, dynamic> _at(
    DateTime? end, {
    DateTime? began,
    String? me,
  }) => withValues(recordedMe(me ?? _talk), {
    'deadline': end?.toIso8601String(),
    'stage_started_at': end == null
        ? null
        : (began ?? sampleClockStart).toIso8601String(),
  });

  static const _night = 'me_choose_prompt_seer';
  static const _talk = 'me_discussion_choose_seer';

  final WidgetTester tester;
  final FakeAudioBackend backend;
  late final LiveGameSetup setup;
  late final DateTime Function() _now;

  /// The reads of the game held back.
  HeldReplies? reads;

  /// When the talk opened.
  DateTime? _began;

  /// How long the phone slept: its clock went on, its stopwatch did not.
  Duration slept = Duration.zero;

  List<FakeLoop> get hearts => [
    for (final loop in backend.loops)
      if (loop.variant == ThemeVariant.heart) loop,
  ];

  /// The server now says that the stage ends in [left].
  Future<void> endsIn(Duration? left, {String? me}) async {
    final now = _now();
    _began ??= now;
    setup.answerMe(
      _at(left == null ? null : now.add(left), began: _began, me: me),
    );
    unawaited(setup.notifier.refresh());
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 1));
    }
  }

  /// The phone is put [away], or taken up again (the setup's own word of a
  /// resume comes a moment later, as the app's does).
  void away(bool away) {
    for (final state in [
      AppLifecycleState.inactive,
      if (away) AppLifecycleState.hidden else AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    if (!away) setup.resume();
  }
}

extension on FakeAudioBackend {
  List<ThemeVariant> get variants => [for (final l in loops) l.variant];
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
        // The end board: until its first card is turned.
        AppScreen.vote || AppScreen.end => ThemeVariant.vote,
        _ => null,
      }, reason: '$screen');
    }
    expect(backend.opens, 0);
  });

  testWidgets('the night is one piece through every window; the talk brings '
      'the light back, then has its quiet', (tester) async {
    final (backend, stage) = await _playing(tester);
    expect(backend.variants, [ThemeVariant.table]);
    for (final screen in [
      AppScreen.yourCard,
      AppScreen.nightBoard,
      AppScreen.yourCard,
      AppScreen.nightBoard,
    ]) {
      stage.at(screen);
      await tester.pump();
      expect(backend.variants, [ThemeVariant.table, ThemeVariant.night]);
    }
    stage.at(AppScreen.talk);
    await tester.pump();
    expect(backend.variants.last, ThemeVariant.dawn);
    expect(backend.loops.last.fadedAt, isNull);
    await tester.pump(Sounds.dawn);
    expect(backend.loops.last.fadedAt, isNotNull);
    await tester.pump(Sounds.dawn);
    expect(backend.loops, hasLength(3));
  });

  testWidgets('a talk with a clock ends in a heart: silent at 0 while the '
      'host waits', (tester) async {
    final talk = await _Talk.pump(tester, left: Sounds.heart * 5);
    await tester.pump(Sounds.heart * 3);
    await tester.pump(Sounds.heart - const Duration(seconds: 1));
    expect(talk.hearts, isEmpty);
    await tester.pump(const Duration(seconds: 1));
    final heart = talk.hearts.single;
    await tester.pump(Sounds.heart - const Duration(milliseconds: 100));
    expect(heart.fadedAt, isNull);
    await tester.pump(const Duration(milliseconds: 100));
    expect(heart.fadedAt, isNotNull);
    await tester.pump(const Duration(minutes: 3));
    expect(talk.hearts, hasLength(1));
  });

  testWidgets('no heart while the server\'s time is not known; told it in the '
      'last seconds, the phone joins the beat where it is', (tester) async {
    final now = sampleClockStart.add(const Duration(minutes: 5));
    final view = _Talk._at(
      now.add(const Duration(seconds: 6)),
      began: now.subtract(const Duration(minutes: 4)),
    );
    final talk = await _Talk.pump(
      tester,
      left: null,
      late: (me: view, now: now),
    );
    final setup = talk.setup;
    setup.ws.addServerEvent(jsonEncode({'type': 'me', 'me': view}));
    await tester.pump();
    await tester.pump(TableSound.quiet);
    expect(setup.notifier.untilServer(setup.game.me.deadline!), isNull);
    expect(talk.hearts, isEmpty);
    talk.reads!.releaseAll();
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 1));
    }
    expect(talk.hearts.single.into, closeTo(7, 0.2));
  });

  testWidgets('a short talk is a heart for its last quarter at most', (
    tester,
  ) async {
    const talkFor = Duration(seconds: 20);
    final talk = await _Talk.pump(tester, left: talkFor);
    await tester.pump(const Duration(seconds: 14));
    expect(talk.hearts, isEmpty);
    await tester.pump(const Duration(seconds: 1));
    expect(talk.hearts.single.into, closeTo(8, 0.1));
  });

  testWidgets('a new end stops the heart; it begins again before that one', (
    tester,
  ) async {
    final talk = await _Talk.pump(tester, left: Sounds.heart * 5);
    await tester.pump(Sounds.heart * 4);
    await tester.pump(const Duration(seconds: 3));
    expect(talk.hearts.single.fadedAt, isNull);
    expect(talk.hearts.single.into, closeTo(0, 0.1));
    await talk.endsIn(Sounds.heart - const Duration(seconds: 1));
    expect(talk.hearts.first.fadedAt, isNotNull, reason: 'a little more');
    expect(talk.hearts.last.into, closeTo(1, 0.1), reason: 'laid out again');
    await talk.endsIn(const Duration(minutes: 1));
    expect(talk.hearts, hasLength(2));
    expect(talk.hearts.last.fadedAt, isNotNull);
    await tester.pump(const Duration(minutes: 1) - Sounds.heart);
    expect(talk.hearts, hasLength(3));
    expect(talk.hearts.last.fadedAt, isNull);
  });

  testWidgets('the heart stops at once when the talk ends early', (
    tester,
  ) async {
    final talk = await _Talk.pump(tester, left: Sounds.heart * 5);
    await tester.pump(Sounds.heart * 4);
    await tester.pump(const Duration(seconds: 3));
    await talk.endsIn(const Duration(minutes: 1), me: 'me_voting_unpicked');
    expect(talk.hearts.single.fadedAt, isNotNull);
    expect(talk.hearts.single.fadeLength, inExclusiveRange(0, 0.2));
    await tester.pump(const Duration(minutes: 1));
    expect(talk.hearts, hasLength(1));
  });

  testWidgets('no heart in a talk without a clock, on a phone that does not '
      'play the tune or is off, or where it would have to be fetched for it', (
    tester,
  ) async {
    for (final (left, opened, held, off) in [
      (null, true, true, false),
      (Sounds.heart * 5, false, true, false),
      (Sounds.heart * 5, true, false, false),
      (Sounds.heart * 5, true, true, true),
    ]) {
      final talk = await _Talk.pump(
        tester,
        left: left,
        opened: opened,
        held: held,
      );
      if (off) Sounds.turn(on: false);
      final fetched = talk.backend.fetches.length;
      await tester.pump(Sounds.heart * 4.2);
      talk.backend.touch();
      await tester.pump(Sounds.heart);
      expect(talk.hearts, isEmpty, reason: '$left $opened $held $off');
      expect(talk.backend.fetches, hasLength(fetched));
      await tester.pumpWidget(const SizedBox());
      Sounds.reset();
    }
  });

  testWidgets('a phone put away for a while in a talk still knows when the '
      'talk ends, though its stopwatch slept', (tester) async {
    const talkFor = Duration(minutes: 4);
    const asleep = Duration(minutes: 2);
    final talk = await _Talk.pump(tester, left: talkFor);
    final end = talk.setup.game.me.deadline!;
    talk.away(true);
    talk.slept += asleep;
    talk.away(false);
    await tester.pump();
    final left = talk.setup.notifier.untilServer(end)!;
    expect(left, lessThanOrEqualTo(talkFor - asleep));
    await tester.pump(TableSound.quiet);
    await tester.pump(left - TableSound.quiet - Sounds.heart);
    expect(talk.hearts, hasLength(1), reason: 'the heart is on time too');
    talk.away(true);
    expect(talk.hearts.single.fadedAt, isNotNull);
    await tester.pump(const Duration(seconds: 5));
    talk.away(false);
    await tester.pump(TableSound.quiet);
    expect(talk.hearts, hasLength(2));
    expect(talk.hearts.last.into, closeTo(6, 0.1), reason: 'where it is');
    await tester.pump(Sounds.heart);
    expect(talk.hearts.last.fadedAt, isNotNull);
  });

  testWidgets('the vote plays on over the end board until its first card '
      'says: a hanged one makes it fall, anything else lets it fade', (
    tester,
  ) async {
    for (final (what, falls) in [
      (() => Sounds.verdict(hanged: true), true),
      (() => Sounds.verdict(hanged: false), false),
      (null, false),
    ]) {
      final (backend, stage) = await _playing(tester);
      stage.at(AppScreen.vote);
      await tester.pump();
      final vote = backend.loops.last;
      expect(vote.variant, ThemeVariant.vote);
      stage.at(AppScreen.end);
      await tester.pump(const Duration(seconds: 2));
      expect(vote.fadedAt, isNull);
      what == null ? await tester.pump(Sounds.overEnd) : what();
      expect(vote.fadedAt, isNotNull);
      expect(vote.fadeLength, greaterThan(1));
      expect(vote.fell, falls);
      // The next game's tune does not wait for the fall.
      stage.at(AppScreen.table);
      await tester.pump();
      await tester.pump();
      expect(backend.loops.last.variant, ThemeVariant.table);
      expect(backend.loops.last.fadedAt, isNull);
      Sounds.verdict(hanged: true);
      expect(backend.loops.last.fadedAt, isNull, reason: 'a late word');
      await tester.pumpWidget(const SizedBox());
      Sounds.reset();
      await tester.pump(const Duration(seconds: 5));
    }
  });

  testWidgets('a phone put away while the vote plays over the end board comes '
      'back to silence', (tester) async {
    final (backend, stage) = await _playing(tester);
    stage.at(AppScreen.vote);
    await tester.pump();
    stage.at(AppScreen.end);
    await tester.pump();
    final played = backend.loops.length;
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    expect(backend.loops.last.fadedAt, isNotNull);
    Sounds.verdict(hanged: true);
    await tester.pump(Sounds.overEnd);
    expect(backend.loops, hasLength(played));
  });

  testWidgets('a stage nobody has named yet changes nothing', (tester) async {
    final (backend, stage) = await _playing(tester);
    stage.at(AppScreen.nightBoard, known: false);
    await tester.pump();
    stage.at(AppScreen.talk);
    await tester.pump();
    expect(backend.variants, [ThemeVariant.table]);
    expect(backend.loops.single.fadedAt, isNotNull);
  });

  testWidgets('a phone that does not play the tune never does, with its '
      'soundboard open in any stage', (tester) async {
    final (backend, stage) = await _playing(tester, opened: false);
    for (final screen in [AppScreen.nightBoard, ...AppScreen.values]) {
      stage.at(screen);
      await tester.pump();
      Sounds.openBoard();
      await tester.pump();
      expect(Sounds.on.value, isFalse);
      expect(backend.fetches, isNot(contains(_file)), reason: '$screen');
      expect(backend.loops, isEmpty, reason: '$screen');
    }
    Sounds.leaveBoard();
    await tester.pump(const Duration(seconds: 10));
  });

  testWidgets('the vote and the fall are heard only where the tune plays: not '
      'with the sound off or on another phone, nor after a reload', (
    tester,
  ) async {
    for (final (opened, off) in [(true, false), (true, true), (false, false)]) {
      for (final reloaded in [false, true]) {
        final (backend, stage) = await _playing(
          tester,
          opened: opened && !reloaded,
          reloaded: reloaded,
        );
        if (off && !reloaded) {
          Sounds.turn(on: false);
          await tester.pump(const Duration(seconds: 1));
        }
        final before = backend.loops.length;
        stage.at(AppScreen.vote);
        await tester.pump();
        await tester.pump(TableSound.quiet);
        stage.at(AppScreen.end);
        await tester.pump();
        Sounds.verdict(hanged: true);
        final plays = opened && !off;
        final reason = 'opened $opened, off $off, reloaded $reloaded';
        expect(backend.loops.length > before, plays, reason: reason);
        expect(backend.loops.any((l) => l.fell), plays, reason: reason);
        await tester.pump(Sounds.overEnd);
        await tester.pumpWidget(const SizedBox());
        Sounds.reset();
        await tester.pump(const Duration(seconds: 5));
      }
    }
  });

  testWidgets('a deal heard before the page is touched: the touch starts the '
      'night, not the table', (tester) async {
    final (backend, stage) = await _playing(tester, touched: false);
    // A browser that does not say whether the page was touched.
    backend.activated = null;
    expect(Sounds.wanted, ThemeVariant.table);
    stage.at(AppScreen.yourCard);
    await tester.pump();
    await tester.tapAt(const Offset(50, 50));
    backend.touch();
    await tester.pump(TableSound.quiet);
    await tester.pump(TableSound.quiet);
    expect(backend.variants, [ThemeVariant.night]);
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
