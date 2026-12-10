import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/feel/phase_change.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/primitives/name_tag.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/primitives/vote_slip.dart';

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

List<NameTag> _tags(WidgetTester tester) =>
    tester.widgetList<NameTag>(find.byType(NameTag)).toList();

Rect _rectOf(WidgetTester tester, NameTag tag) =>
    tester.getRect(find.byWidget(tag));

/// The size [tag]'s name is drawn at, text scale and all.
double _drawn(WidgetTester tester, NameTag tag, double scale) {
  final text = tester.widget<Text>(
    find.descendant(of: find.byWidget(tag), matching: find.byType(Text)),
  );
  return text.style!.fontSize! * scale;
}

void main() {
  // The tags keep one room all through a stage, the room of the whole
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

  // 04 and 08: the tags in seat order on the rows right over the button,
  // none on it, the last row the same gap above it at every count.
  for (final (screen, sample) in [
    ('04', 'me_look_stage'),
    ('08', 'me_discussion_choose_seer'),
  ]) {
    testWidgets('$screen at five on a 360x640 phone: the tags in seat order '
        'on the rows right over the button', (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final me = sheet.recordedMe(sample);
      final shell = await ShellSetup.pump(tester, me);
      await shell.settle(tester);
      final button = tester.getRect(find.byType(PrimaryButton));
      final tags = _tags(tester);
      expect(tags, hasLength(5));
      final rects = {for (final tag in tags) tag.name: _rectOf(tester, tag)};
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

  // Only a fold slides the tags: a new phone size or text size puts each
  // tag in its new place in the next frame.
  for (final (screen, sample) in [
    ('04', 'me_look_stage'),
    ('08', 'me_discussion_choose_seer'),
  ]) {
    testWidgets('$screen at ten: a new phone size or text size puts every '
        'tag in its place at once', (tester) async {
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
        for (final tag in _tags(tester)) tag.name: _rectOf(tester, tag),
      };
      await shell.settle(tester);
      for (final tag in _tags(tester)) {
        expect(next[tag.name], _rectOf(tester, tag), reason: tag.name);
      }
      await shell.close(tester);
    });
  }

  // One size for every tag on a screen: 16 where every name drawn at 16
  // fits, 14 on a phone too short for that, never smaller; and the name is
  // drawn at that size, not set smaller again.
  for (final screen in ['04', '08']) {
    testWidgets('$screen at ten with long names: every tag at 14 on a '
        '360x640 phone, at 16 on a 412x915 one, drawn so', (tester) async {
      addTearDown(tester.view.reset);
      tester.view.devicePixelRatio = 1;
      for (final (phone, size, drawn) in [
        (const Size(360, 640), TagSize.small, 14.0),
        (const Size(412, 915), TagSize.full, 16.0),
      ]) {
        tester.view.physicalSize = phone;
        final shell = await ShellSetup.pump(
          tester,
          _withPending(screens[screen]!.last, 9),
        );
        await shell.settle(tester);
        final tags = _tags(tester);
        expect(tags.map((t) => t.size).toSet(), {size}, reason: '$phone');
        for (final tag in tags.where((t) => t.state == TagState.pending)) {
          expect(
            _drawn(tester, tag, 1),
            drawn,
            reason: '${tag.name} on $phone',
          );
        }
        await shell.close(tester);
      }
    });
  }

  // Every name still to go is on the screen whole at the narrowest phone
  // and the largest text: no tag is a sigil alone, over 04's card, on 08's
  // board, or under the button.
  for (final screen in ['04', '08']) {
    testWidgets('$screen at ten with long names at 360x640: every name still '
        'to go whole, over the button', (tester) async {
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
        final tags = _tags(tester);
        expect(tags, hasLength(10), reason: 'text x$textScale');
        final named = tags.where((t) => t.state == TagState.pending).toList();
        expect(named, hasLength(9), reason: 'text x$textScale');
        final board = _seen(tester, ScreenPart.board);
        final button = tester.getRect(find.byType(PrimaryButton));
        for (final tag in named) {
          final rect = _rectOf(tester, tag);
          final why = '${tag.name} at text x$textScale';
          expect(screenRect.intersect(rect), rect, reason: why);
          expect(rect.top, greaterThanOrEqualTo(board.bottom), reason: why);
          expect(rect.bottom, lessThanOrEqualTo(button.top), reason: why);
        }
        await shell.close(tester);
      }
    });
  }

  // 09: a voter's mark is on their own row, the sigil folded into a green
  // seal; a row keeps its size and its place whoever has voted.
  testWidgets('09 at ten with long names: a seal for the sigil on each '
      "voter's row, every row where it was", (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final names = {for (final (name, _) in sheet.tenNames) name};
    Future<Map<String, (Rect, TagState)>> rows(Set<String> pending) async {
      final shell = await ShellSetup.pump(
        tester,
        sheet.pendingOnly(
          sheet.tenLong(sheet.recordedMe('me_voting_unpicked')),
          pending,
        ),
      );
      await shell.settle(tester);
      final slips = {
        for (final slip in tester.widgetList<VoteSlip>(find.byType(VoteSlip)))
          if (!slip.noOne)
            slip.name: (tester.getRect(find.byWidget(slip)), slip.wait),
      };
      await shell.close(tester);
      return slips;
    }

    final open = await rows(names);
    final half = await rows({sheet.tenNames[1].$1});
    expect(open.keys, half.keys);
    for (final name in open.keys) {
      expect(half[name]!.$1, open[name]!.$1, reason: name);
      expect(open[name]!.$2, TagState.pending, reason: name);
      expect(
        half[name]!.$2,
        name == sheet.tenNames[1].$1 ? TagState.pending : TagState.done,
        reason: name,
      );
    }
    expect(find.byType(NameTag), findsNothing);
  });
}
