// A tag that is done fades where it lies, once, while the rest of its row
// closes up (04) or stays (09); and it is waited for no more from its first
// frame, whatever is still painted of it.

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/primitives/name_tag.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/domain/game_me.dart';
import 'package:midnight_village/features/game/presentation/shell/vote_screen.dart';

import '../../../helpers/component_sheet.dart' show learnedOverrides;
import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/contract/server_json.dart' show withValues;
import '../../../helpers/pump_skinned.dart';
import '../../../helpers/sheet/sheet_data.dart' as sheet;
import '../../../helpers/shell_setup.dart';

const _frame = Duration(milliseconds: 20);

/// The frames of a whole fade.
final _frames = Motion.settle.inMilliseconds ~/ _frame.inMilliseconds;

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(360, 640);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Finder _tag(String name) =>
    find.byWidgetPredicate((w) => w is NameTag && w.name == name);

/// How much of each of [name]'s tags is painted, by every fade above it.
List<double> _painted(String name) => [
  for (final at in _tag(name).evaluate()) _share(at.renderObject!),
];

double _share(RenderObject tag) {
  var share = 1.0;
  for (RenderObject? up = tag; up != null; up = up.parent) {
    if (up is RenderAnimatedOpacity) share *= up.opacity.value;
    if (up is RenderOpacity) share *= up.opacity;
  }
  return share;
}

/// The one painted share of [name]'s tag in each of the next [count] frames;
/// 0 when it is gone.
Future<List<double>> _film(WidgetTester tester, String name, int count) async {
  final seen = <double>[];
  for (var i = 0; i < count; i++) {
    await tester.pump(_frame);
    final now = _painted(name);
    expect(now.length, lessThanOrEqualTo(1), reason: '$name twice, frame $i');
    seen.add(now.isEmpty ? 0 : now.single);
  }
  return seen;
}

/// [seen] is one fade from whole to gone.
void _expectFade(List<double> seen) {
  expect(
    seen.where((s) => s > 0.05 && s < 0.95).length,
    greaterThan(3),
    reason: 'seen going: $seen',
  );
  for (var i = 1; i < seen.length; i++) {
    expect(seen[i], lessThanOrEqualTo(seen[i - 1]), reason: '$seen');
  }
}

/// 04 at five, this phone ready, the other four still to look.
Future<ShellSetup> _look(WidgetTester tester, {bool still = false}) async {
  final shell = await ShellSetup.pump(
    tester,
    sheet.recordedMe('me_look_ready'),
    disableAnimations: still,
  );
  await shell.settle(tester);
  expect(_painted(sheet.cleo.name), [1.0]);
  return shell;
}

/// Cleo is ready, and the phone has heard it.
Future<void> _cleoIsReady(WidgetTester tester, ShellSetup shell) async {
  shell.ws.addServerEvent(
    withValues(ContractSamples.map('ws/game/progress_talk_gone'), {
      'stage': 'look',
      'done': 2,
      'needed': 5,
      'pending': [sheet.ben.id, sheet.dev.id, sheet.esme.id],
      'gone': <int>[],
    }),
  );
  await tester.pump();
  await tester.pump();
}

final _names = [for (final (name, _) in sheet.tenNames) name];

/// 09 at ten, this phone's vote given, [pending] still to vote.
Future<void> _vote(
  WidgetTester tester,
  Set<String> pending, {
  bool still = false,
}) {
  final me = GameMe.fromJson(
    sheet.pendingOnly(
      sheet.tenLong(sheet.recordedMe('me_voting_locked')),
      pending,
    ),
  );
  return pumpSkinned(
    tester,
    ProviderScope(
      overrides: learnedOverrides({...Cue.values}),
      child: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: still),
          child: VoteView(
            me: me,
            pick: me.myVote?.choice,
            clock: null,
            onPick: (_) {},
            onLock: (_) {},
          ),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('04: a friend becomes ready: their tag is seen going, once, and '
      'is gone after it', (tester) async {
    _phone(tester);
    final shell = await _look(tester);
    await _cleoIsReady(tester, shell);
    expect(_painted(sheet.cleo.name).single, greaterThan(0.95));
    _expectFade(await _film(tester, sheet.cleo.name, _frames - 1));
    await tester.pump(_frame * 2);
    expect(_tag(sheet.cleo.name), findsNothing);
    await shell.close(tester);
  });

  testWidgets('04: the rest of the row closes up as the tag fades, not after '
      'it', (tester) async {
    _phone(tester);
    final shell = await _look(tester);
    double at(String name) => tester.getRect(_tag(name)).left;
    final others = [sheet.ben.name, sheet.dev.name, sheet.esme.name];
    final from = {for (final name in others) name: at(name)};
    await _cleoIsReady(tester, shell);
    await tester.pump(Motion.settle ~/ 2);
    final halfway = {for (final name in others) name: at(name)};
    await tester.pump(Motion.settle ~/ 2);
    await tester.pump(_frame);
    final end = {for (final name in others) name: at(name)};
    final moved = [
      for (final name in others)
        if ((end[name]! - from[name]!).abs() > 1) name,
    ];
    expect(moved, isNotEmpty);
    for (final name in moved) {
      final share = (halfway[name]! - from[name]!) / (end[name]! - from[name]!);
      expect(share, inExclusiveRange(0.2, 1), reason: name);
    }
    await shell.close(tester);
  });

  testWidgets('04: a fading tag lies under those that close up over it', (
    tester,
  ) async {
    _phone(tester);
    final shell = await _look(tester);
    await _cleoIsReady(tester, shell);
    await tester.pump(Motion.settle ~/ 2);
    final drawn = [
      for (final tag in tester.widgetList<NameTag>(find.byType(NameTag)))
        tag.name,
    ];
    expect(drawn, hasLength(4));
    expect(drawn.first, sheet.cleo.name, reason: 'painted first: $drawn');
    await shell.close(tester);
  });

  testWidgets('04: a screen reader hears no "still to go" on a tag that is '
      'fading', (tester) async {
    final semantics = tester.ensureSemantics();
    _phone(tester);
    final shell = await _look(tester);
    Set<String> waitedFor() => {
      for (final node
          in find.semantics
              .byPredicate((n) => n.value.contains(SpokenCopy.stillToGo))
              .evaluate())
        node.label,
    };
    expect(waitedFor(), contains(sheet.cleo.name));
    await _cleoIsReady(tester, shell);
    await tester.pump(_frame * 3);
    expect(_painted(sheet.cleo.name).single, inExclusiveRange(0, 1));
    expect(waitedFor(), {sheet.ben.name, sheet.dev.name, sheet.esme.name});
    await shell.close(tester);
    semantics.dispose();
  });

  testWidgets('04 with less movement: the tag is gone at once', (tester) async {
    _phone(tester);
    final shell = await _look(tester, still: true);
    await _cleoIsReady(tester, shell);
    expect(_tag(sheet.cleo.name), findsNothing);
    await shell.close(tester);
  });

  final (one, two) = (_names[1], _names[2]);

  testWidgets('09: a friend votes: their tag is seen going, once, and is gone '
      'after it; the other stays where it was', (tester) async {
    _phone(tester);
    await _vote(tester, {one, two});
    await tester.pumpAndSettle();
    expect(_painted(one), [1.0]);
    final place = tester.getRect(_tag(two));
    await _vote(tester, {two});
    expect(_painted(one).single, greaterThan(0.95));
    _expectFade(await _film(tester, one, _frames - 1));
    expect(tester.getRect(_tag(two)), place);
    await tester.pump(_frame * 2);
    expect(_tag(one), findsNothing);
    expect(tester.getRect(_tag(two)), place);
  });

  testWidgets('09: a vote taken back while its tag fades: the one tag comes '
      'back from where it was to whole', (tester) async {
    _phone(tester);
    await _vote(tester, {one, two});
    await tester.pumpAndSettle();
    await _vote(tester, {two});
    final going = await _film(tester, one, _frames ~/ 2);
    expect(going.last, inExclusiveRange(0.05, 0.95));
    await _vote(tester, {one, two});
    final back = await _film(tester, one, _frames + 2);
    var least = going.last;
    for (final now in back) {
      expect(now, greaterThanOrEqualTo(least - 0.001), reason: '$going $back');
      least = now;
    }
    expect(back.last, 1);
  });

  testWidgets('09 with less movement: the tag is gone at once, and back at '
      'once', (tester) async {
    _phone(tester);
    await _vote(tester, {one, two}, still: true);
    await tester.pumpAndSettle();
    await _vote(tester, {two}, still: true);
    await tester.pump();
    expect(_tag(one), findsNothing);
    await _vote(tester, {one, two}, still: true);
    await tester.pump();
    expect(_painted(one), [1.0]);
  });
}
