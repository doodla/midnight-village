import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/primitives/sliced_art.dart';
import 'package:midnight_village/features/game/domain/end_board_metrics.dart';
import 'package:midnight_village/features/game/domain/end_story.dart';
import 'package:midnight_village/features/game/domain/night_timeline.dart';
import 'package:midnight_village/features/game/presentation/end/end_board_window.dart';
import 'package:midnight_village/features/game/presentation/end/end_foot.dart';
import 'package:midnight_village/features/game/presentation/end/end_night.dart';

import '../../../../test_screens/end_board_pages.dart' show endTen;
import '../../../../test_screens/end_night_pages.dart' show nobodyActs;
import '../../../../test_screens/reading_floor.dart';
import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/end_board_plans.dart' show endScreens;
import '../../../helpers/end_board_pump.dart';
import '../../../helpers/end_lifts.dart';
import '../../../helpers/end_links.dart';
import '../../../helpers/end_seated.dart';
import '../../../helpers/outcome_samples.dart';
import '../../../helpers/truncated_text.dart';
import '../../../helpers/finger.dart';

// What happened, swept (docs/specs/frontend/end-board.md, section 8): at
// every step of every recorded night, on three phones at three text sizes,
// every card the step is about is whole on the screen before it plays:
// inside the screen, and at its name and its four corners the first thing a
// finger would meet is that card (not the eave, the foot's lip, the banner,
// another card, or nothing because it is clipped off). The deal brings
// "you" into view. Every link keeps the links' rules (on the cards' edges,
// in the window, crossing no other card or seal, its ends saying what
// happened). A middle card lifted onto the board lies on no player's card,
// seal or tag, whoever the step is about; a night that lifts one is played on
// a guest's phone too, whose foot is taller and whose seal is elsewhere. The
// banner's words are whole on the screen, no word is cut and nothing is under
// the reading floor.

/// Every recorded results body with a night, ten players, a night where
/// nobody acted, and four at the table where the lone Werewolf's card is in
/// the row over two others'.
final _games = <(String, Map<String, dynamic> Function())>[
  for (final info in ContractSamples.index)
    if (info.name.startsWith('http/game/results') &&
        info.status == 200 &&
        ContractSamples.map(info.name)['night_timeline'] != null)
      (
        info.name.substring('http/game/'.length),
        () => recordedResults(info.name.substring('http/game/'.length)),
      ),
  ('ten', endTen),
  ('nobody acts', nobodyActs),
  ('four, the lone Werewolf peeks', endFourPeeked),
];

/// Where a step about two players finds no room for both: a guest's window on
/// the shortest phone at large text shows 197 points, and their cards are 104
/// high each. That step's cards are not asked to be whole there.
const _tooLowForTwo = {
  'ten, a guest at 360x640 text x1.3',
  'ten, a guest at 360x640 text x1.6',
};

/// Whether the night of [results] is about a middle card at any step.
bool _aboutMiddles(Map<String, dynamic> results) => endStoryOf(
  outcomeOf(results),
)!.steps.any((step) => step.places.any((place) => place is CenterPlace));

/// Where [place]'s card is drawn at night, as the night keys it.
Element? _cardOf(EndNight night, CardPlace place) =>
    night.placeKey(place).currentContext as Element?;

/// What is wrong with how [place]'s card is seen: null when it is whole.
/// A player's card is whole in the board's window: under the eave (the
/// roof), above the foot's torn lip, clear of the banner and inside the
/// screen. A middle card is whole on the screen. Neither lies under the
/// "Go on".
String? unseen(WidgetTester tester, EndNight night, CardPlace place) {
  final element = _cardOf(night, place);
  if (element == null) return '$place is not drawn';
  final box = element.renderObject! as RenderBox;
  final rect = box.localToGlobal(Offset.zero) & box.size;
  final size = tester.view.physicalSize / tester.view.devicePixelRatio;
  var room = (Offset.zero & size).inflate(0.5);
  if (place is PlayerPlace) {
    final window = tester.getRect(find.byType(EndBoardWindow));
    final roof = tester.getRect(find.byType(BoardRoof));
    final foot = tester.getRect(find.byType(EndFootBand));
    room = room.intersect(
      Rect.fromLTRB(
        window.left,
        roof.bottom,
        window.right,
        foot.top - EndMetrics.lip,
      ).inflate(0.5),
    );
    for (final banner in find.byType(BannerSlice).evaluate()) {
      final b = tester.getRect(find.byWidget(banner.widget));
      if (b.overlaps(rect.deflate(1))) {
        return '$place $rect under the banner $b';
      }
    }
  }
  if (!room.contains(rect.topLeft) || !room.contains(rect.bottomRight)) {
    return '$place $rect is not whole in $room';
  }
  final cue = find.text(StoryCopy.goOn);
  if (cue.evaluate().isNotEmpty) {
    final c = tester.getRect(cue);
    if (c.overlaps(rect.deflate(1))) return '$place $rect under the cue $c';
  }
  return null;
}

void main() {
  for (final (name, results, viewer) in [
    for (final (name, results) in _games) ...[
      (name, results, 0),
      if (_aboutMiddles(results())) ('$name, a guest', results, 1),
    ],
  ]) {
    for (final size in endScreens) {
      for (final scale in const [1.0, 1.3, 1.6]) {
        final state =
            '$name at ${size.width.toInt()}x${size.height.toInt()} '
            'text x$scale';
        testWidgets('$state: every card of every step whole on screen', (
          tester,
        ) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          await pumpEndBoardOn(
            tester,
            results(),
            scale: scale,
            viewer: viewer,
            host: viewer == 0,
          );
          await tester.pump(const Duration(seconds: 1));
          await pressLikeAFinger(tester, find.textContaining('happened').first);
          await tester.pump();
          final night = tester
              .widget<EndNightScope>(find.byType(EndNightScope))
              .notifier!;
          final story = night.story!;
          final you = [
            for (final MapEntry(:key) in story.dealt.players.entries)
              if (key == outcomeOf(results()).seats[viewer].id)
                PlayerPlace(key),
          ];
          for (var i = 0; i <= story.steps.length; i++) {
            if (i > 0) night.next();
            await tester.pump();
            final places = i == 0 ? you : story.steps[i - 1].places;
            final why = '${night.line} (step $i)';
            await tester.pump(night.clock.duration);
            await tester.pump(Motion.scene);
            final tooLow =
                _tooLowForTwo.contains(state) &&
                places.whereType<PlayerPlace>().length > 1;
            for (final place in places) {
              if (tooLow) continue;
              expect(unseen(tester, night, place), isNull, reason: why);
            }
            // Nor does one of them lie on another (a card lifted to the
            // window's edge on one that is).
            final rects = [
              for (final p in places.whereType<PlayerPlace>())
                tester.getRect(find.byKey(night.placeKey(p))).deflate(2),
            ];
            for (final (k, a) in rects.indexed) {
              for (final b in rects.skip(k + 1)) {
                expect(a.overlaps(b), isFalse, reason: '$why: $a $b');
              }
            }
            // Its links keep the links' rules (test/helpers/end_links.dart).
            expect(nightLinkFaults(tester), isEmpty, reason: why);
            // The board reaches the foot: no sky between them.
            expect(
              tester.getRect(find.byType(BoardFrame)).bottom,
              greaterThanOrEqualTo(
                tester.getRect(find.byType(EndFootBand)).top -
                    EndMetrics.lip -
                    0.5,
              ),
              reason: why,
            );
            // Nor does a middle card lifted onto the board lie on anyone's.
            expect(nightLiftFaults(tester), isEmpty, reason: why);
            expect(tester.takeException(), isNull, reason: why);
            expect(truncatedText(tester), isEmpty, reason: why);
            expect(readingFloorBreaches(tester), isEmpty, reason: why);
            // The banner says the step, every word on the screen.
            final words = find.descendant(
              of: find.byType(BannerSlice),
              matching: find.byType(Text),
            );
            expect(
              tester
                  .widgetList<Text>(words)
                  .map((t) => t.data)
                  .join(' ')
                  .replaceAll(RegExp(r'\s+'), ' '),
              night.line,
              reason: why,
            );
            for (final e in words.evaluate()) {
              final r = tester.getRect(find.byWidget(e.widget));
              expect(
                r.left >= -0.5 && r.right <= size.width + 0.5,
                isTrue,
                reason: '$why: $r',
              );
            }
          }
          night.next();
          await tester.pump();
          expect(night.on, isFalse, reason: 'a tap after the last: the result');
        });
      }
    }
  }
}
