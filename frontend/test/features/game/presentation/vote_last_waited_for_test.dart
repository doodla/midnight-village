// 09: whoever the table still waits on is on the screen of a phone that has
// voted. The rows never change places (a given vote can still be changed), so
// where the ballot does not fit whole the foot shows the tags of those still
// to vote, once they fit on two lines; and the ballot gives up their room
// once, not at every vote.

import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/primitives/name_tag.dart';
import 'package:midnight_village/design_system/primitives/paper_mark.dart';
import 'package:midnight_village/design_system/primitives/player_row.dart';
import 'package:midnight_village/design_system/primitives/primary_button.dart';
import 'package:midnight_village/design_system/primitives/screen_frame.dart';
import 'package:midnight_village/design_system/primitives/square_foot.dart';
import 'package:midnight_village/design_system/primitives/vote_slip.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/domain/game_me.dart';
import 'package:midnight_village/features/game/presentation/shell/vote_screen.dart';

import '../../../helpers/component_sheet.dart' show learnedOverrides;
import '../../../helpers/pump_skinned.dart';
import '../../../helpers/screen_sweep.dart' show sweepScales, sweepSizes;
import '../../../helpers/sheet/sheet_data.dart' as sheet;
import '../../../helpers/truncated_text.dart';

final _names = [for (final (name, _) in sheet.tenNames) name];

/// Ten at the table, [pending] still to vote, this phone's own given or not.
GameMe _ten(Iterable<String> pending, {bool voted = true}) => GameMe.fromJson(
  sheet.pendingOnly(
    sheet.tenLong(
      sheet.recordedMe(voted ? 'me_voting_locked' : 'me_voting_unpicked'),
    ),
    pending.toSet(),
  ),
);

/// [others] to vote for, the first [pending] of them still to vote (null: as
/// recorded); [short]: under names of a few letters.
GameMe _table(
  int others, {
  required bool voted,
  int? pending,
  bool short = false,
}) {
  var json = sheet.tenLong(
    sheet.recordedMe(voted ? 'me_voting_locked' : 'me_voting_unpicked'),
  );
  final targets = (json['vote_targets'] as List).take(others).toList();
  if (pending != null) {
    json = sheet.pendingOnly(json, {
      for (final seat in GameMe.fromJson(json).seats)
        if (targets.take(pending).contains(seat.id)) seat.name,
    });
  }
  json['vote_targets'] = targets;
  if (short) {
    var text = jsonEncode(json);
    for (final (i, name) in _names.indexed) {
      text = text.replaceAll(jsonEncode(name), '"P$i"');
    }
    json = jsonDecode(text) as Map<String, dynamic>;
  }
  return GameMe.fromJson(json);
}

Future<void> _show(
  WidgetTester tester,
  GameMe me, {
  bool rule = false,
  Key? key,
}) async {
  await pumpSkinned(
    tester,
    ProviderScope(
      key: key,
      overrides: learnedOverrides({...Cue.values}),
      child: VoteView(
        me: me,
        rule: rule,
        pick: me.myVote?.choice,
        clock: null,
        onPick: (_) {},
        onLock: (_) {},
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void _phone(WidgetTester tester, Size size, [double textScale = 1]) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

/// The tags in the foot, whose player is still to vote.
List<NameTag> _tags(WidgetTester tester) => tester
    .widgetList<NameTag>(
      find.descendant(
        of: find.byType(SquareFoot),
        matching: find.byType(NameTag),
      ),
    )
    .toList();

/// What of [at] no clip above it takes away, on the screen.
Rect _seen(WidgetTester tester, Element at) {
  final box = at.renderObject! as RenderBox;
  var seen = MatrixUtils.transformRect(
    box.getTransformTo(null),
    Offset.zero & box.size,
  ).intersect(Offset.zero & tester.view.physicalSize);
  RenderObject child = box;
  for (var up = child.parent; up != null; up = up.parent) {
    if (up.describeApproximatePaintClip(child) case final clip?) {
      seen = seen.intersect(
        MatrixUtils.transformRect(up.getTransformTo(null), clip),
      );
    }
    child = up;
  }
  return seen;
}

/// Whether the name and the hourglass of [who] on [paper] are both whole on
/// the screen.
bool _whole(WidgetTester tester, Widget paper, String who) {
  for (final part in [find.text(who), find.byType(WaitingMark)]) {
    final at = find.descendant(of: find.byWidget(paper), matching: part);
    if (at.evaluate().isEmpty) return false;
    final drawn = tester.getRect(at);
    final seen = _seen(tester, at.evaluate().single);
    if ((seen.height - drawn.height).abs() > 0.5 ||
        (seen.width - drawn.width).abs() > 0.5) {
      return false;
    }
  }
  return true;
}

bool _scrolls(WidgetTester tester) =>
    tester
        .state<ScrollableState>(
          find
              .ancestor(
                of: find.byType(VoteSlip).first,
                matching: find.byType(Scrollable),
              )
              .first,
        )
        .position
        .maxScrollExtent >
    0;

void main() {
  testWidgets(
    'the lines on who dies cost no name its place, nor make the names small',
    (tester) async {
      final wrong = <String>[];
      var said = 0;
      for (final size in sweepSizes) {
        for (final scale in sweepScales) {
          _phone(tester, size, scale);
          for (final others in [2, 4, 6, 7, 8, 9]) {
            for (final (voted, pending, short) in [
              (false, null, false),
              (true, null, false),
              // Opened again on a given vote, when the tags fit in the foot.
              (true, 1, true),
              (true, 3, true),
            ]) {
              final me = _table(
                others,
                voted: voted,
                pending: pending,
                short: short,
              );
              final looks = <Object>[];
              for (final rule in [false, true]) {
                await _show(tester, me, rule: rule, key: UniqueKey());
                final slips = tester.widgetList<VoteSlip>(
                  find.byType(VoteSlip),
                );
                looks.add((
                  slips.first.size == PlayerRowSize.compact,
                  find.byType(FadingScroll).evaluate().isEmpty,
                ));
                final line = find.textContaining(
                  VoteCopy.rule.split('. ').last,
                );
                if (line.evaluate().isNotEmpty) {
                  said++;
                  if (find.text(VoteCopy.noOneRule).evaluate().isEmpty) {
                    wrong.add('$size x$scale, $others: No one says nothing');
                  }
                }
              }
              if (looks[0] != looks[1]) {
                wrong.add(
                  '$size x$scale, $others, voted $voted, '
                  'pending $pending: $looks',
                );
              }
            }
          }
        }
      }
      expect(wrong, isEmpty);
      expect(said, greaterThan(0));
    },
  );

  testWidgets('the lines on who dies come and go on the board that stands', (
    tester,
  ) async {
    _phone(tester, const Size(412, 915));
    final me = _table(4, voted: false);
    final lines = [
      find.textContaining(VoteCopy.rule.split('. ').last),
      find.text(VoteCopy.noOneRule),
    ];
    for (final rule in [false, true, false]) {
      await _show(tester, me, rule: rule);
      for (final line in lines) {
        expect(line, rule ? findsOneWidget : findsNothing);
      }
    }
  });

  for (final size in sweepSizes) {
    for (final scale in sweepScales) {
      testWidgets('09 at ten, ${size.width.round()}x${size.height.round()} '
          'at text x$scale, your vote given: each other player in turn the '
          'last one waited for is on the screen, sign and name whole, with no '
          'scroll', (tester) async {
        _phone(tester, size, scale);
        final you = _ten(const []).playerId;
        for (final seat in _ten(const []).seats) {
          if (seat.id == you) continue;
          await _show(tester, _ten([seat.name]));
          final papers = <Widget>[
            ..._tags(tester).where((t) => t.name == seat.name),
            ...tester
                .widgetList<VoteSlip>(find.byType(VoteSlip))
                .where((s) => s.name == seat.name),
          ];
          expect(
            papers.any((p) => _whole(tester, p, seat.name)),
            isTrue,
            reason: seat.name,
          );
          expect(truncatedText(tester), isEmpty, reason: seat.name);
          await tester.pumpWidget(const SizedBox());
        }
      });
    }
  }

  testWidgets('09 at ten on the smallest phone: no tags before you vote, none '
      'while they take more than two lines; then the ballot gives up their '
      'room once, to the last vote, and no tag moves', (tester) async {
    _phone(tester, const Size(360, 640), 1.6);
    double foot() => tester.getSize(find.byType(SquareFoot)).height;
    Rect button() => tester.getRect(find.byType(PrimaryButton));

    await _show(tester, _ten([_names[1]], voted: false));
    expect(_tags(tester), isEmpty, reason: 'your own vote comes first');
    final plain = foot();
    final at = button();
    await tester.pumpWidget(const SizedBox());

    final others = [
      for (final seat in _ten(const []).seats)
        if (seat.id != _ten(const []).playerId) seat.name,
    ];
    double? grown;
    final places = <String, Rect>{};
    for (var left = others.length; left >= 1; left--) {
      final pending = others.sublist(others.length - left);
      await _show(tester, _ten(pending));
      expect(button(), at, reason: '$left left: the button');
      final tags = _tags(tester);
      if (tags.isEmpty) {
        expect(grown, isNull, reason: '$left left: tags stay once shown');
        expect(foot(), plain, reason: '$left left');
        continue;
      }
      expect({for (final t in tags) t.name}, pending.toSet());
      expect({
        for (final t in tags) tester.getRect(find.byWidget(t)).top,
      }, hasLength(lessThanOrEqualTo(2)));
      for (final t in tags) {
        final at = tester.getRect(find.byWidget(t));
        expect(places.putIfAbsent(t.name, () => at), at, reason: t.name);
      }
      grown ??= foot();
      expect(foot(), grown, reason: '$left left: the foot does not jump');
    }
    expect(grown, isNotNull);
  });

  testWidgets('09: a ballot whole on the screen has no tags in its foot', (
    tester,
  ) async {
    _phone(tester, const Size(412, 915));
    await _show(
      tester,
      GameMe.fromJson(
        sheet.pendingOnly(sheet.recordedMe('me_voting_locked'), {
          sheet.dev.name,
        }),
      ),
    );
    expect(_tags(tester), isEmpty);
    expect(find.byType(VoteSlip), findsWidgets);
  });

  testWidgets('09 at ten: the tags go when the phone turns out tall enough', (
    tester,
  ) async {
    _phone(tester, const Size(360, 640));
    await _show(tester, _ten([_names[1]]));
    expect(_tags(tester), hasLength(1));
    expect(_scrolls(tester), isTrue);
    tester.view.physicalSize = const Size(412, 1400);
    await tester.pumpAndSettle();
    expect(_tags(tester), isEmpty);
  });

  testWidgets('09 at ten on a very short phone: the tags are there however it '
      'got its height', (tester) async {
    // Under 500 high the board keeps its least height and the page scrolls.
    _phone(tester, const Size(360, 480));
    await _show(tester, _ten([_names[1]]));
    expect(_tags(tester), hasLength(1), reason: 'opened at 480');
    for (final height in [460.0, 420.0, 480.0, 640.0]) {
      tester.view.physicalSize = Size(360, height);
      await tester.pumpAndSettle();
      expect(_tags(tester), hasLength(1), reason: 'turned to $height');
    }
  });
}
