import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage_platform_interface/flutter_secure_storage_platform_interface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:midnight_village/app.dart';
import 'package:midnight_village/core/requests/player_request.dart';
import 'package:midnight_village/core/storage/refused_storage.dart';
import 'package:midnight_village/core/storage/tab_storage.dart';
import 'package:midnight_village/core/storage/tab_storage_provider.dart';
import 'package:midnight_village/features/auth/domain/auth_state.dart';
import 'package:midnight_village/features/auth/domain/user.dart';
import 'package:midnight_village/features/auth/presentation/auth_notifier.dart';
import 'package:midnight_village/features/game/domain/game_me.dart';
import 'package:midnight_village/features/game/presentation/new_build_provider.dart';
import 'package:midnight_village/features/game/presentation/reader_start_provider.dart';
import 'package:midnight_village/features/lobby/domain/where_am_i.dart';
import 'package:midnight_village/features/lobby/presentation/join_flow.dart';
import 'package:midnight_village/features/lobby/presentation/scan/scan_session.dart';
import 'package:midnight_village/features/lobby/presentation/where_am_i_provider.dart';

// The page starting once more for a screen reader (`ReaderStart`), held by
// what the app has going on, with the app's own providers.

MyTable _seat(GamePhase? phase) => MyTable.parse({
  'table': {
    'lobby_code': 'K7QX4M',
    'game_type': 'onuw',
    'status': phase == null ? 'waiting' : 'in_game',
    'is_host': false,
    'token': 'moon',
    'game': phase == null ? null : {'game_id': 'g1', 'phase': phase.name},
  },
})!;

void main() {
  late MemoryTabStorage tab;
  late int reloads;
  SemanticsHandle? reader;

  setUp(() {
    tab = MemoryTabStorage();
    reloads = 0;
  });

  ProviderContainer open({MyTable? seat, bool browser = true, String? own}) {
    final container = ProviderContainer(
      overrides: [
        inBrowserProvider.overrideWithValue(browser),
        tabOpenerProvider.overrideWithValue(() => tab),
        tabStorageProvider.overrideWithValue(tab),
        pageReloadProvider.overrideWithValue(() async => reloads++),
        myTableProvider.overrideWith((ref) => seat),
        if (own != null)
          authProvider.overrideWithValue(
            AuthState.authenticated(User(id: 1, displayName: own)),
          ),
      ],
    );
    addTearDown(container.dispose);
    container.read(readerStartProvider);
    return container;
  }

  Future<void> field(WidgetTester tester, String text) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Material(
          child: TextFormField(autofocus: true, initialValue: text),
        ),
      ),
    );
    await tester.pump();
  }

  void readerOn() => reader = SemanticsBinding.instance.ensureSemantics();
  void readerOff() => reader?.dispose();

  testWidgets('a half-typed name on 01: one start, and the name is there '
      'after it', (tester) async {
    final page = open();
    page.read(joinDraftProvider.notifier).keep(const JoinDraft(name: 'Ros'));
    await field(tester, 'Ros');
    readerOn();
    expect(reloads, 1);
    page.dispose();

    final next = open();
    expect(next.read(joinDraftProvider).name, 'Ros');
    readerOff();
    await field(tester, 'Ros');
    readerOn();
    expect(reloads, 1);
    readerOff();
    next.dispose();
  }, semanticsEnabled: false);

  testWidgets('the account\'s own name, shown and not typed: it starts', (
    tester,
  ) async {
    final page = open(own: 'Rosalind')..read(authProvider);
    await field(tester, 'Rosalind');
    readerOn();
    expect(reloads, 1);
    readerOff();
    page.dispose();
  }, semanticsEnabled: false);

  testWidgets('text nothing keeps is not thrown away', (tester) async {
    final page = open();
    await field(tester, 'Ros');
    readerOn();
    expect(reloads, 0);
    readerOff();
    page.dispose();
  }, semanticsEnabled: false);

  for (final (phase, starts) in [
    (GamePhase.night, 0),
    (GamePhase.voting, 0),
    (GamePhase.results, 1),
    (null, 1),
  ]) {
    testWidgets('seated, ${phase?.name ?? 'no game'}: $starts', (tester) async {
      final page = open(seat: _seat(phase));
      await page.read(myTableProvider.future);
      await field(tester, '');
      readerOn();
      expect(reloads, starts);
      readerOff();
      page.dispose();
    }, semanticsEnabled: false);
  }

  testWidgets('a request on its way: the start waits for its answer', (
    tester,
  ) async {
    final page = open();
    await field(tester, '');
    final answer = Completer<void>();
    final sent = playerRequest((_) => answer.future);
    readerOn();
    await tester.pump(Duration.zero);
    expect(reloads, 0);

    answer.complete();
    await sent;
    await tester.pump(Duration.zero);
    expect(reloads, 1);
    readerOff();
    page.dispose();
  }, semanticsEnabled: false);

  testWidgets('a join still reading its seat: the start waits for it', (
    tester,
  ) async {
    final page = open();
    await field(tester, '');
    final flow = page.read(joinFlowProvider.notifier)
      // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
      ..state = const JoinFlowState(busy: JoinWay.join);
    await playerRequest((_) async {});
    readerOn();
    await tester.pump(Duration.zero);
    expect(reloads, 0);

    // ignore: invalid_use_of_protected_member, invalid_use_of_visible_for_testing_member
    flow.state = const JoinFlowState();
    await page.pump();
    await tester.pump(Duration.zero);
    expect(reloads, 1);
    readerOff();
    page.dispose();
  }, semanticsEnabled: false);

  testWidgets('the scanner open is not closed by a start', (tester) async {
    final page = open();
    page.read(scanSessionProvider.notifier).open();
    await field(tester, '');
    readerOn();
    expect(reloads, 0);
    readerOff();
    page.dispose();
  }, semanticsEnabled: false);

  testWidgets('a half-typed code starts, and is there after it', (
    tester,
  ) async {
    final page = open();
    page
        .read(joinDraftProvider.notifier)
        .keep(const JoinDraft(code: 'K7Q', codeOpen: true));
    await field(tester, 'K7Q');
    readerOn();
    expect(reloads, 1);
    readerOff();
    page.dispose();
    final next = open();
    expect(next.read(joinDraftProvider).code, 'K7Q');
    next.dispose();
  }, semanticsEnabled: false);

  testWidgets('a browser that keeps no sign-in never starts anew', (
    tester,
  ) async {
    final kept = FlutterSecureStoragePlatform.instance;
    mindRefusedStorage(refuses: () => true);
    addTearDown(() {
      mindRefusedStorage(refuses: () => false);
      FlutterSecureStoragePlatform.instance = kept;
    });
    final page = open();
    expect(page.read(readerStartProvider), isNull);
    page.dispose();
  }, semanticsEnabled: false);

  testWidgets('a browser that refuses the first save, after the start: the '
      'sign-in is not started away', (tester) async {
    final kept = FlutterSecureStoragePlatform.instance;
    addTearDown(() {
      mindRefusedStorage(refuses: () => false);
      FlutterSecureStoragePlatform.instance = kept;
    });
    final page = open();
    await field(tester, '');
    mindRefusedStorage(refuses: () => true);
    readerOn();
    expect(reloads, 0);
    readerOff();
    page.dispose();
  }, semanticsEnabled: false);

  testWidgets('the app starts it, before any field', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          inBrowserProvider.overrideWithValue(true),
          tabOpenerProvider.overrideWithValue(() => tab),
          pageReloadProvider.overrideWithValue(() async => reloads++),
        ],
        child: const App(),
      ),
    );
    final page = ProviderScope.containerOf(tester.element(find.byType(App)));
    expect(page.read(readerStartProvider.exists), isTrue);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(minutes: 1));
  }, semanticsEnabled: false);

  testWidgets('the installed app never starts anew', (tester) async {
    final page = open(browser: false);
    await field(tester, '');
    readerOn();
    expect(reloads, 0);
    readerOff();
    page.dispose();
  }, semanticsEnabled: false);
}
