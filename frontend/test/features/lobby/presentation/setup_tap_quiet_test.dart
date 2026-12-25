import 'package:dio/dio.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/faces/role_steps.dart';
import 'package:midnight_village/design_system/faces/role_steps_card.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/design_system/primitives/chips.dart';
import 'package:midnight_village/design_system/primitives/notice.dart';
import 'package:midnight_village/design_system/primitives/role_card.dart';
import 'package:midnight_village/features/lobby/domain/lobby_state.dart';
import 'package:midnight_village/features/lobby/presentation/deck_screen.dart';
import 'package:midnight_village/features/lobby/presentation/notes_line.dart';

import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/drawn_place.dart';
import '../../../helpers/finger.dart';
import '../../../helpers/mock_http_client.dart';
import '../../../helpers/table_setup.dart';

// Speed: a tap on a role on 03 changes that card and the count, twice over:
// when it is shown and when the server answers. The rest of the page is not
// built, measured or painted for it, and a part that does change is never
// left behind.

Finder _card(RoleId role) =>
    find.byWidgetPredicate((w) => w is RoleCard && w.role == role);

/// Where [element] is on 03: the card or the count it is in, or its nearest
/// widgets.
String _placeOf(Element element) {
  String? place(Widget w) => switch (w) {
    RoleCard(:final role) => role.name,
    DeckCount() => 'count',
    _ => null,
  };
  var found = place(element.widget);
  final near = ['${element.widget.runtimeType}'];
  element.visitAncestorElements((a) {
    found ??= place(a.widget);
    if (near.length < 6) near.add('${a.widget.runtimeType}');
    return found == null;
  });
  return found ?? near.join(' < ');
}

/// The words built and the words painted over [act], by where they are.
Future<({Set<String> built, Set<String> painted})> _wordsOver(
  Future<void> Function() act,
) async {
  final built = <String>{};
  final painted = <String>{};
  debugOnRebuildDirtyWidget = (element, _) {
    if (element.widget is Text) built.add(_placeOf(element));
  };
  debugOnProfilePaint = (object) {
    if (object is! RenderParagraph) return;
    if (object.debugCreator case DebugCreator(:final element)) {
      painted.add(_placeOf(element));
    }
  };
  try {
    await act();
  } finally {
    debugOnRebuildDirtyWidget = null;
    debugOnProfilePaint = null;
  }
  return (built: built, painted: painted);
}

/// [lobby], an open table, with [here] at it.
void _seat(Map<String, dynamic> lobby, int here) {
  final people = (lobby['players'] as List).cast<Map<String, dynamic>>();
  lobby['players'] = [
    for (var i = 0; i < here; i++)
      if (i < people.length)
        people[i]
      else
        {
          ...people.last,
          'user': {
            ...people.last['user'] as Map<String, dynamic>,
            'id': 900 + i,
            'display_name': 'Friend $i',
          },
        },
  ];
  lobby['seats_range'] = [here, 10];
}

void main() {
  /// 03 on the host's phone (Tia's table for eight with four here and a deck
  /// of her own, unless [sample] says another); the stand-in server keeps what
  /// it is sent, but refuses the first change when [refusesFirst].
  Future<TableSetup> open(
    WidgetTester tester, {
    String sample = 'detail_seats_8_four_here',
    bool refusesFirst = false,
    int? here,
  }) async {
    final lobby = v2Lobby(sample);
    if (here != null) _seat(lobby, here);
    final setup = await TableSetup.pump(
      tester,
      lobby: lobby,
      viewer: (lobby['host'] as Map)['display_name'] as String,
    );
    var rev = lobby['rev'] as int? ?? 0;
    var refuses = refusesFirst;
    void answer(RequestOptions request) {
      if (request.method == 'PATCH' && refuses) {
        refuses = false;
        return setup.answerPatch(
          ContractSamples.map('http/lobby/settings_invalid'),
          status: 400,
        );
      }
      if (request.method == 'PATCH') {
        final given = ((request.data as Map)['settings'] as Map)
            .cast<String, dynamic>();
        final roles = (given['roles'] as Map).cast<String, int>();
        (lobby['settings'] as Map).addAll(given);
        lobby['deck_cards'] = roles;
        lobby['rev'] = ++rev;
        (lobby['deal'] as Map)['have'] = roles.values.fold(0, (a, b) => a + b);
      }
      setup.http.answer(request.method, request.path, lobby);
    }

    for (final method in ['GET', 'PATCH']) {
      setup.http.answerEach(
        method: method,
        path: '/lobbies/${setup.code}/',
        answer: answer,
      );
    }
    await tester.ensureVisible(find.text(TableCopy.editDeck));
    await tester.pump();
    await pressLikeAFinger(tester, find.text(TableCopy.editDeck));
    await setup.settle(tester);
    expect(find.text(DeckCopy.headline), findsOneWidget);
    await tester.ensureVisible(_card(RoleId.hunter));
    await setup.settle(tester);
    return setup;
  }

  int count(WidgetTester tester, RoleId role) =>
      tester.widget<RoleCard>(_card(role)).count;

  int patches(TableSetup setup) =>
      setup.http.requests.where((r) => r.method == 'PATCH').length;

  testWidgets('03 open while the text grows and the phone gets narrower looks '
      'as it does opened that way', (tester) async {
    void set({required double text, required double wide}) {
      tester.platformDispatcher.textScaleFactorTestValue = text;
      tester.view.physicalSize = Size(wide, 844) * tester.view.devicePixelRatio;
    }

    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    addTearDown(tester.view.resetPhysicalSize);
    List<String> words() => [
      for (final paragraph
          in find
              .descendant(
                of: find.byType(DeckScreen),
                matching: find.byType(RichText),
              )
              .evaluate()
              .map((e) => e.renderObject)
              .whereType<RenderParagraph>())
        '${paragraph.text.toPlainText()} ${paragraph.size}',
    ];

    var setup = await open(tester);
    set(text: 1, wide: 390);
    await setup.settle(tester);
    final before = words();
    set(text: 1.3, wide: 360);
    await setup.settle(tester);
    final changed = words();
    await tester.pumpWidget(const SizedBox());
    setup = await open(tester);
    await setup.settle(tester);
    expect(changed, words());
    expect(changed, isNot(before));
  });

  testWidgets('03: a role put in, and taken out, builds and paints the words '
      'of its card and the count, and no others', (tester) async {
    final setup = await open(tester);
    expect(count(tester, RoleId.hunter), 0);

    final added = await _wordsOver(() async {
      await pressLikeAFinger(tester, _card(RoleId.hunter));
      await setup.settle(tester);
    });
    expect(count(tester, RoleId.hunter), 1);
    expect(patches(setup), 1, reason: 'the server answered too');
    expect(added.built, {'hunter', 'count'});
    expect(added.painted, {'hunter', 'count'});

    final minus = find.descendant(
      of: _card(RoleId.hunter),
      matching: find.byIcon(Icons.remove),
    );
    final removed = await _wordsOver(() async {
      await pressLikeAFinger(tester, minus);
      await setup.settle(tester);
    });
    expect(count(tester, RoleId.hunter), 0);
    expect(patches(setup), 2);
    expect(removed.built, {'hunter', 'count'});
    expect(removed.painted, {'hunter', 'count'});
    await setup.close(tester);
  });

  testWidgets('03: two taps on two roles are both in the deck sent (a card '
      'not built again still reads the deck as it is)', (tester) async {
    final setup = await open(tester);
    await pressLikeAFinger(tester, _card(RoleId.hunter));
    await setup.settle(tester);
    await tester.ensureVisible(_card(RoleId.tanner));
    await pressLikeAFinger(tester, _card(RoleId.tanner));
    await setup.settle(tester);

    final sent = setup.http.requests.lastWhere((r) => r.method == 'PATCH');
    final roles = ((sent.data as Map)['settings'] as Map)['roles'] as Map;
    expect(roles['Hunter'], 1);
    expect(roles['Tanner'], 1);
    await setup.close(tester);
  });

  testWidgets('03: a role put in is in the sheet of another card held next '
      '(that card is not drawn again for it)', (tester) async {
    final setup = await open(tester);
    expect(count(tester, RoleId.tanner), 0);
    final before = setup.lobby!['deck_cards'] as Map;
    await tester.ensureVisible(_card(RoleId.tanner));
    await pressLikeAFinger(tester, _card(RoleId.tanner));
    await setup.settle(tester);
    expect(count(tester, RoleId.tanner), 1);

    await tester.ensureVisible(_card(RoleId.robber));
    await tester.longPress(_card(RoleId.robber));
    await setup.settle(tester);
    final inGame = {
      for (final name in before.keys) ?RoleId.fromServer('$name'),
      RoleId.robber,
    };
    final shown = tester.widget<RoleStepsCard>(find.byType(RoleStepsCard));
    final now = RoleSteps.sheet(
      RoleId.robber,
      inGame: {...inGame, RoleId.tanner},
    );
    expect(shown.steps, now);
    expect(now, isNot(RoleSteps.sheet(RoleId.robber, inGame: inGame)));
    await setup.close(tester);
  });

  testWidgets('03: a friend who joins and one who leaves move "N of M" '
      '(the server takes the same range of numbers all the '
      'while, so nothing else on the line changes)', (tester) async {
    final setup = await open(tester, sample: 'detail_seats_8_custom_alone');
    final lobby = setup.lobby!;
    final people =
        v2Lobby('detail_seats_8_four_here')['players'] as List<dynamic>;

    void expectHere(int here) => expect(
      find.text(TableCopy.seated.fill({'d': here, 'n': 8})),
      findsOneWidget,
    );

    expectHere(1);
    for (final here in [2, 3, 2]) {
      lobby['players'] = people.take(here).toList();
      setup.event({
        ...ContractSamples.map('ws/lobby/lobby_update_seats_joined'),
        'data': lobby,
      });
      await setup.settle(tester);
      expect(lobby['seats_range'], [3, 10]);
      expectHere(here);
    }
    await setup.close(tester);
  });

  testWidgets('03: at a table set for a number, a card tapped on the Classic '
      'deck makes it the host\'s own: Classic is no longer lit', (
    tester,
  ) async {
    final setup = await open(tester, sample: 'settings_back_to_auto');
    List<String> lit() => [
      for (final chip in tester.widgetList<PresetChip>(find.byType(PresetChip)))
        if (chip.selected) chip.label,
    ];
    expect(lit(), ['Classic']);

    await pressLikeAFinger(tester, _card(RoleId.hunter));
    expect(lit(), isEmpty, reason: 'shown at the tap');
    await setup.settle(tester);
    expect(patches(setup), 1);
    expect(lit(), isEmpty, reason: 'and when the server has answered');
    await setup.close(tester);
  });

  testWidgets('03: at an open table a friend sits down as the finger lifts, '
      'before a frame shows it: the deck sent is for a number the server '
      'takes', (tester) async {
    final setup = await open(tester, sample: 'detail_deck_simple_7');
    final lobby = setup.lobby!;
    final joined = ContractSamples.map('ws/lobby/lobby_update_joined');
    final finger = await tester.startGesture(
      tester.getCenter(_card(RoleId.hunter)),
    );
    for (var i = 0; i < fingerFrames; i++) {
      await tester.pump(fingerFrame);
    }

    lobby['players'] = (joined['data'] as Map)['players'];
    lobby['seats_range'] = [8, 10];
    lobby['rev'] = (lobby['rev'] as int) + 1;
    setup.event({...joined, 'data': lobby});
    await tester.idle();
    expect(tester.widget<DeckView>(find.byType(DeckView)).lobby.seatsRange, [
      7,
      10,
    ], reason: 'no frame has shown the friend yet');
    await finger.up();
    await setup.settle(tester);

    expect((setup.patches.single! as Map)['seats'], 8);
    await setup.close(tester);
  });

  testWidgets('03: the first card of an open table brings the seats and the '
      'count, and nothing moves for them: a second tap at once lands on the '
      'card meant', (tester) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(360, 640);
    addTearDown(tester.view.reset);
    final setup = await open(tester, sample: 'detail_auto_deck_5');
    final page = {
      'a deck chip': find.text(DeckCopy.chips.first),
      'a card': _card(RoleId.hunter),
      'a length': find.text(DeckCopy.talk),
      'the count': find.byType(DeckCount),
    };
    Map<String, double> tops() =>
        page.map((what, at) => MapEntry(what, drawnPlace(tester, at).top));
    final before = tops();
    final meant = tester.getCenter(_card(RoleId.tanner));

    await pressLikeAFinger(tester, _card(RoleId.hunter));
    expect(tops(), before, reason: 'as it is tapped');
    final finger = await tester.startGesture(meant);
    for (var i = 0; i < fingerFrames; i++) {
      await tester.pump(fingerFrame);
    }
    await finger.up();
    await setup.settle(tester);
    expect(count(tester, RoleId.hunter), 1);
    expect(count(tester, RoleId.tanner), 1);
    expect(tops(), before, reason: 'and when the server has answered');
    await setup.close(tester);
  });

  for (final (wide, high) in [(320, 568), (360, 640), (390, 844), (411, 869)]) {
    testWidgets('03: the first card of an open table moves nothing, however '
        'many are here and at every text size, at $wide', (tester) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = Size(wide.toDouble(), high.toDouble());
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final moved = <String>[];
      for (var here = 3; here <= 10; here++) {
        for (final text in [1.0, 1.15, 1.3, 1.6, 2.0]) {
          tester.platformDispatcher.textScaleFactorTestValue = text;
          final setup = await open(
            tester,
            sample: 'detail_auto_deck_5',
            here: here,
          );
          double top(Finder at) => drawnPlace(tester, at).top;
          final card = _card(RoleId.hunter);
          final before = (top(card), top(find.byType(DeckCount)));
          await pressLikeAFinger(tester, card);
          await setup.settle(tester);
          expect(count(tester, RoleId.hunter), 1);
          final after = (top(card), top(find.byType(DeckCount)));
          if (after != before) moved.add('$here here, x$text: $before $after');
          await setup.close(tester);
          await tester.pumpWidget(const SizedBox());
        }
      }
      expect(moved, isEmpty);
    });
  }

  for (final (wide, high) in [(360, 640), (390, 844), (411, 915), (430, 932)]) {
    testWidgets('03: every role put in and taken out again, at the end of the '
        'page, leaves the cards where they are, at $wide', (tester) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = Size(wide.toDouble(), high.toDouble());
      addTearDown(tester.view.reset);
      final setup = await open(tester);
      final page = Scrollable.of(
        tester.element(find.text(DeckCopy.talk)),
      ).position;
      final moved = <String>[];
      for (final role in deckOrder) {
        final minus = find.descendant(
          of: _card(role),
          matching: find.byIcon(Icons.remove),
        );
        while (count(tester, role) < 1) {
          await tester.ensureVisible(_card(role));
          await setup.settle(tester);
          await pressLikeAFinger(tester, _card(role));
          await setup.settle(tester);
        }
        page.jumpTo(page.maxScrollExtent);
        await setup.settle(tester);
        final at = tester.getCenter(minus);
        if (at.dy < 0) continue;
        final before = drawnPlace(tester, _card(role)).top;
        await pressLikeAFinger(tester, minus);
        await setup.settle(tester);
        final after = drawnPlace(tester, _card(role)).top;
        if (after != before) moved.add('${role.name} out: ${after - before}');
      }
      expect(moved, isEmpty);
      await setup.close(tester);
    });
  }

  testWidgets('03: "Try again" comes and goes, and no card moves for it, also '
      'at the end of the page', (tester) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    final setup = await open(tester);
    final path = '/lobbies/${setup.code}/';
    final page = Scrollable.of(
      tester.element(find.text(DeckCopy.talk)),
    ).position;
    page.jumpTo(page.maxScrollExtent);
    await setup.settle(tester);
    ({double count, double talk}) tops() => (
      count: drawnPlace(tester, find.byType(DeckCount)).top,
      talk: drawnPlace(tester, find.text(DeckCopy.talk)).top,
    );
    final before = tops();
    final card = _card(
      [RoleId.tanner, RoleId.hunter, RoleId.drunk, RoleId.minion].firstWhere((
        role,
      ) {
        final at = tester.getCenter(_card(role));
        return count(tester, role) == 0 && at.dy > 60 && at.dy < before.count;
      }),
    );
    final held = setup.http.hold(method: 'PATCH', path: path);
    await pressLikeAFinger(tester, card);
    setup.http.stopHolding(method: 'PATCH', path: path);
    held.lose();
    await setup.settle(tester);
    expect(find.text(BannerCopy.tryAgain), findsOneWidget);
    expect(tops(), before);
    await pressLikeAFinger(tester, find.text(BannerCopy.tryAgain));
    await setup.settle(tester);
    expect(find.text(BannerCopy.tryAgain), findsNothing);
    expect(tops(), before);
    await setup.close(tester);
  });

  testWidgets('03: the lowest card in sight, tapped twice over the count: the '
      'second tap does nothing, and the last row scrolls clear of the count', (
    tester,
  ) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(360, 640);
    addTearDown(tester.view.reset);
    final setup = await open(tester, sample: 'detail_auto_deck_5');
    // Not a card's: the grid has a scroller of its own.
    final page = Scrollable.of(
      tester.element(find.text(DeckCopy.talk)),
    ).position;
    final foot = tester.getRect(find.byType(DeckCount));
    final low = Offset(
      tester.getCenter(_card(RoleId.hunter)).dx,
      foot.top - 24,
    );
    page.jumpTo(
      page.pixels + tester.getCenter(_card(RoleId.hunter)).dy - low.dy,
    );
    await setup.settle(tester);
    final before = {
      for (final card in tester.widgetList<RoleCard>(find.byType(RoleCard)))
        card.role: card.count,
    };

    for (var tap = 0; tap < 2; tap++) {
      final finger = await tester.startGesture(low);
      for (var i = 0; i < fingerFrames; i++) {
        await tester.pump(fingerFrame);
      }
      await finger.up();
      await tester.pump();
      expect(tester.getRect(find.byType(DeckCount)), foot);
    }
    await setup.settle(tester);
    expect(find.text(DeckCopy.headline), findsOneWidget, reason: 'still 03');
    expect(
      {
        for (final card in tester.widgetList<RoleCard>(find.byType(RoleCard)))
          if (card.count != before[card.role]) card.role,
      },
      {RoleId.hunter},
    );

    page.jumpTo(page.maxScrollExtent);
    await setup.settle(tester);
    expect(
      tester.getRect(find.byType(NotesLine)).bottom,
      lessThanOrEqualTo(tester.getRect(find.byType(DeckCount)).top),
    );
    await setup.close(tester);
  });

  testWidgets('03 on a low phone with a change not sent: the count and "Try '
      'again" share one line, and a whole row of cards still shows', (
    tester,
  ) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(360, 640);
    addTearDown(tester.view.reset);
    final setup = await open(tester);
    setup.http.answerEach(
      method: 'PATCH',
      path: '/lobbies/${setup.code}/',
      answer: (_) => setup.answerPatch(const {}, status: 503),
    );
    await pressLikeAFinger(tester, _card(RoleId.hunter));
    await setup.settle(tester);
    final sign = tester.getRect(find.text(BannerCopy.tryAgain));
    final count = tester.getRect(find.byType(DeckCount));
    expect(count.top, lessThanOrEqualTo(sign.top));
    expect(count.height, lessThanOrEqualTo(64));
    final card = tester.getRect(_card(RoleId.hunter));
    expect(count.top, greaterThan(card.height + Space.xl));
    await setup.close(tester);
  });

  /// What the host sends and sees when two fingers lift from two cards, the
  /// first change answered as [first] says: with a frame drawn between the two
  /// lifts, or none.
  Future<({List<Object?> sent, int hunter, int tanner, bool notSent})>
  twoFingers(
    WidgetTester tester, {
    required String sample,
    required String first,
    required bool frameBetween,
  }) async {
    // A phone's size: both cards are on the glass at once.
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    final setup = await open(
      tester,
      sample: sample,
      refusesFirst: first == 'refused',
    );
    final path = '/lobbies/${setup.code}/';
    final held = setup.http.hold(method: 'PATCH', path: path);

    Future<TestGesture> down(RoleId role) {
      final at = tester.getCenter(_card(role));
      final under = Touch.at(at)?.action.widget;
      expect(under, isA<RoleCard>().having((c) => c.role, 'role', role));
      return tester.startGesture(at);
    }

    final hunter = await down(RoleId.hunter);
    final tanner = await down(RoleId.tanner);
    for (var i = 0; i < fingerFrames; i++) {
      await tester.pump(fingerFrame);
    }
    await hunter.up();
    if (frameBetween) await tester.pump();
    await tanner.up();
    await tester.pump();
    expect(count(tester, RoleId.hunter), 1, reason: 'shown at once');
    expect(count(tester, RoleId.tanner), 1, reason: 'shown at once');

    expect(held.length, 1, reason: 'one change out at a time');
    setup.http.stopHolding(method: 'PATCH', path: path);
    first == 'lost' ? held.lose() : held.release();
    await setup.settle(tester);
    final seen = (
      sent: setup.patches,
      hunter: count(tester, RoleId.hunter),
      tanner: count(tester, RoleId.tanner),
      notSent: find.byType(Notice).evaluate().isNotEmpty,
    );
    await setup.close(tester);
    return seen;
  }

  for (final (table, sample, own) in [
    ('a deck of the host\'s own', 'detail_seats_8_four_here', true),
    ('the Classic deck for a number', 'settings_back_to_auto', false),
    ('the Simple deck at an open table', 'detail_deck_simple_7', false),
  ]) {
    for (final first in ['taken', 'refused', 'lost']) {
      testWidgets('03, $table: two cards tapped before the next frame are both '
          'in the deck, the first change $first, as when a frame is drawn '
          'between them', (tester) async {
        final apart = await twoFingers(
          tester,
          sample: sample,
          first: first,
          frameBetween: true,
        );
        final together = await twoFingers(
          tester,
          sample: sample,
          first: first,
          frameBetween: false,
        );
        expect(together.sent, apart.sent);
        final roles = (together.sent.last! as Map)['roles'] as Map;
        expect((roles['Hunter'], roles['Tanner']), (1, 1));
        expect(
          (together.hunter, together.tanner),
          (apart.hunter, apart.tanner),
        );
        expect((together.hunter, together.tanner), (1, 1));
        expect(together.notSent, apart.notSent);
        // The second change carries all of the first at a deck of the host's
        // own; at an automatic one it does not say whose deck it is.
        expect(together.notSent, first == 'lost' && !own);
      });
    }
  }
}
