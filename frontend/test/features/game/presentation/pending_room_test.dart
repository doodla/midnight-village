import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/feel/phase_change.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/primitives/player_seal.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/primitives/seal_turn.dart';
import 'package:midnight_village/design_system/primitives/vote_slip.dart';
import 'package:midnight_village/features/game/presentation/shell/pending_names.dart';

import '../../../helpers/sheet/sheet_data.dart' as sheet;
import '../../../helpers/shell_setup.dart';

/// [sample] at ten with long names and [count] of them still to go: none;
/// one other; or everyone but one other, this phone's player among them.
Map<String, dynamic> _withPending(String sample, int count) {
  final me = sheet.tenLong(sheet.recordedMe(sample));
  final names = [for (final (name, _) in sheet.tenNames) name];
  final pending = switch (count) {
    0 => <String>{},
    1 => {names[1]},
    _ => {names.first, ...names.skip(2).take(count - 1)},
  };
  return sheet.pendingOnly(me, pending);
}

Finder _partFinder(Object name) =>
    find.byWidgetPredicate((w) => w is ChangePart && w.name == name).first;

Rect _part(WidgetTester tester, Object name) =>
    tester.getRect(_partFinder(name));

/// The part of [name] that shows: where the band and the board scroll
/// together (the least height is more than the phone leaves), what is
/// inside the scroll's window.
Rect _seen(WidgetTester tester, Object name) {
  final part = _part(tester, name);
  final scroll = find.ancestor(
    of: _partFinder(name),
    matching: find.byType(Scrollable),
  );
  if (scroll.evaluate().isEmpty) return part;
  return part.intersect(tester.getRect(scroll.first));
}

Future<(Rect, Rect)> _placesOf(
  WidgetTester tester,
  Map<String, dynamic> me,
  double textScale,
) async {
  final shell = await ShellSetup.pump(tester, me, textScale: textScale);
  await shell.settle(tester);
  final places = (
    _part(tester, ScreenPart.board),
    tester.getRect(find.byType(PrimaryButton)),
  );
  await shell.close(tester);
  return places;
}

List<PlayerSeal> _seals(WidgetTester tester) =>
    tester.widgetList<PlayerSeal>(find.byType(PlayerSeal)).toList();

Rect _rectOf(WidgetTester tester, PlayerSeal seal) =>
    tester.getRect(find.byWidget(seal));

void main() {
  // The seals keep one room all through a stage, the room of the whole
  // table, so the board above them and the button under them never move as
  // players finish.
  const screens = {
    '04': ['me_look_stage', 'me_look_ready'],
    '08': ['me_discussion_choose_seer', 'me_talk_ready'],
    '09': ['me_voting_unpicked', 'me_voting_locked'],
  };
  for (final MapEntry(key: screen, value: samples) in screens.entries) {
    for (final textScale in [1.0, 1.6]) {
      testWidgets('$screen at text x$textScale: the board and the button '
          'stay put with 0, 1 and 9 still to go, before and after this '
          'phone is done', (tester) async {
        tester.view.physicalSize = const Size(360, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final places = <String, (Rect, Rect)>{};
        for (final sample in samples) {
          for (final count in [0, 1, 9]) {
            places['$sample, $count to go'] = await _placesOf(
              tester,
              _withPending(sample, count),
              textScale,
            );
          }
        }
        final (board, button) = places.values.first;
        for (final MapEntry(:key, value: (b, p)) in places.entries) {
          expect(b, board, reason: '$key: the board');
          expect(p.bottom, button.bottom, reason: '$key: the button');
        }
      });
    }
  }

  // 04, 08 and 09: the seals in seat order on the rows right over the
  // button, none on it.
  for (final (screen, sample) in [
    ('04', 'me_look_stage'),
    ('08', 'me_discussion_choose_seer'),
    ('09', 'me_voting_unpicked'),
  ]) {
    testWidgets('$screen at five on a 360x640 phone: the seals in seat order '
        'on the rows right over the button', (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final me = sheet.recordedMe(sample);
      final shell = await ShellSetup.pump(tester, me);
      await shell.settle(tester);
      final button = tester.getRect(find.byType(PrimaryButton));
      final seals = _seals(tester);
      expect(seals, hasLength(5));
      final rects = {
        for (final seal in seals) seal.name: _rectOf(tester, seal),
      };
      final read = rects.keys.toList()
        ..sort((a, b) {
          final top = rects[a]!.top.compareTo(rects[b]!.top);
          return top != 0 ? top : rects[a]!.left.compareTo(rects[b]!.left);
        });
      expect(read, [
        for (final p in (me['players'] as List).cast<Map>())
          p['display_name'] as String,
      ]);
      final lowest = rects.values
          .map((r) => r.bottom)
          .reduce((a, b) => a > b ? a : b);
      expect(lowest, lessThanOrEqualTo(button.top));
      expect(button.top - lowest, lessThanOrEqualTo(Space.xl));
      await shell.close(tester);
    });
  }

  // Nothing slides a seal: a new phone size or text size puts each seal in
  // its new place in the next frame.
  for (final (screen, sample) in [
    ('04', 'me_look_stage'),
    ('08', 'me_discussion_choose_seer'),
    ('09', 'me_voting_unpicked'),
  ]) {
    testWidgets('$screen at ten: a new phone size or text size puts every '
        'seal in its place at once', (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final shell = await ShellSetup.pump(tester, _withPending(sample, 9));
      await shell.settle(tester);
      tester.view.physicalSize = const Size(360, 640);
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      await tester.pump();
      await tester.pump();
      final next = {
        for (final seal in _seals(tester)) seal.name: _rectOf(tester, seal),
      };
      await shell.settle(tester);
      for (final seal in _seals(tester)) {
        expect(next[seal.name], _rectOf(tester, seal), reason: seal.name);
      }
      await shell.close(tester);
    });
  }

  // One size for every seal in every state, and the shelf's room set by
  // the number of players and the width alone: the same at every text size,
  // whoever is done.
  for (final screen in screens.keys) {
    testWidgets('$screen at ten: every seal one size, done or not, the '
        'shelf one room at every text size', (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final rooms = <String, Size>{};
      for (final textScale in [1.0, 1.6]) {
        for (final count in [0, 1, 9]) {
          final shell = await ShellSetup.pump(
            tester,
            _withPending(screens[screen]!.last, count),
            textScale: textScale,
          );
          await shell.settle(tester);
          final why = '$count to go at text x$textScale';
          final seals = _seals(tester);
          expect(seals, hasLength(10), reason: why);
          for (final seal in seals) {
            expect(
              tester.getSize(find.byWidget(seal)),
              const Size.square(PlayerSeal.cell),
              reason: '${seal.name}, $why',
            );
            expect(
              tester.getSize(
                find.descendant(
                  of: find.byWidget(seal),
                  matching: find.byType(SealTurn),
                ),
              ),
              const Size.square(PlayerSeal.size),
              reason: '${seal.name}, $why',
            );
          }
          final shelf = tester.getSize(find.byType(PendingNames));
          expect(
            shelf.height,
            PendingNames.roomFor(10, shelf.width),
            reason: why,
          );
          rooms[why] = shelf;
          await shell.close(tester);
        }
      }
      expect(rooms.values.toSet(), hasLength(1), reason: '$rooms');
    });
  }

  // Every seal is on the screen whole at the narrowest phone and the
  // largest text: none over 04's card, on 08's board, or under the button.
  for (final screen in screens.keys) {
    testWidgets('$screen at ten at 360x640: every seal whole, between the '
        'board and the button', (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      for (final textScale in [1.0, 1.6]) {
        final shell = await ShellSetup.pump(
          tester,
          _withPending(screens[screen]!.last, 9),
          textScale: textScale,
        );
        await shell.settle(tester);
        final screenRect = Offset.zero & const Size(360, 640);
        final seals = _seals(tester);
        expect(seals, hasLength(10), reason: 'text x$textScale');
        final board = _seen(tester, ScreenPart.board);
        final button = tester.getRect(find.byType(PrimaryButton));
        for (final seal in seals) {
          final rect = _rectOf(tester, seal);
          final why = '${seal.name} at text x$textScale';
          expect(screenRect.intersect(rect), rect, reason: why);
          expect(rect.top, greaterThanOrEqualTo(board.bottom), reason: why);
          expect(rect.bottom, lessThanOrEqualTo(button.top), reason: why);
        }
        await shell.close(tester);
      }
    });
  }

  // 09: the shelf takes only its seals' room, so the ballot keeps room to
  // choose in at the narrowest phone and the largest text: four rows whole
  // at least.
  testWidgets('09 at ten at 360x640 and text x1.6: at least four ballot '
      'rows whole on the screen', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final shell = await ShellSetup.pump(
      tester,
      _withPending('me_voting_unpicked', 9),
      textScale: 1.6,
    );
    await shell.settle(tester);
    final slips = find.byType(VoteSlip);
    final window = tester.getRect(
      find.ancestor(of: slips.first, matching: find.byType(Scrollable)).first,
    );
    final whole = [
      for (final slip in slips.evaluate())
        if (tester.getRect(find.byWidget(slip.widget)) case final row
            when row.top >= window.top - 0.5 &&
                row.bottom <= window.bottom + 0.5)
          row,
    ];
    expect(whole.length, greaterThanOrEqualTo(4));
    await shell.close(tester);
  });

  // 09: the rows are for choosing only; who has voted is on the shelf, so
  // a row keeps its look, its size and its place whoever has voted.
  testWidgets('09 at ten with long names: no mark on any row, every row '
      'where it was, whoever has voted', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final names = {for (final (name, _) in sheet.tenNames) name};
    Future<Map<String, Rect>> rows(Set<String> pending) async {
      final shell = await ShellSetup.pump(
        tester,
        sheet.pendingOnly(
          sheet.tenLong(sheet.recordedMe('me_voting_unpicked')),
          pending,
        ),
      );
      await shell.settle(tester);
      expect(
        find.descendant(
          of: find.byType(VoteSlip),
          matching: find.byType(SealTurn),
        ),
        findsNothing,
      );
      final slips = {
        for (final slip in tester.widgetList<VoteSlip>(find.byType(VoteSlip)))
          if (!slip.noOne) slip.name: tester.getRect(find.byWidget(slip)),
      };
      await shell.close(tester);
      return slips;
    }

    final open = await rows(names);
    final half = await rows({sheet.tenNames[1].$1});
    expect(open.keys, half.keys);
    for (final name in open.keys) {
      expect(half[name], open[name], reason: name);
    }
  });
}
