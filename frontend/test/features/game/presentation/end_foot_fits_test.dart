import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/layout/space.dart';
import 'package:midnight_village/design_system/primitives/pending.dart';
import 'package:midnight_village/features/game/domain/game_outcome.dart';
import 'package:midnight_village/features/game/presentation/end/end_foot.dart';
import 'package:midnight_village/features/game/presentation/end/end_night_foot.dart';
import 'package:midnight_village/features/settings/presentation/settings_opener.dart';

import '../../../helpers/end_board_pump.dart';
import '../../../helpers/outcome_samples.dart';
import '../../../helpers/reach.dart';
import '../../../helpers/test_fonts.dart';
import '../../../helpers/truncated_text.dart';

// The end board's foot at every width and text size a phone has: nothing over
// the edge, no word cut, every button a finger's size and clear of the cog.
// Not asked here: how much board is left over it. On 320 x 568 at double text
// a foot that also says "Not sent." reaches up under the roof.

const _phones = [
  Size(320, 568),
  Size(360, 640),
  Size(390, 844),
  Size(412, 915),
];
const _texts = [1.0, 1.3, 1.6, 2.0];
const _finger = 48 - 0.1;

/// The server's longest name, in wide letters.
const _host = 'Maximilian Alexander';

typedef _Foot = ({
  String name,
  bool host,
  bool marked,
  RequestFailure? failure,
  EndAct? busy,
});

const List<_Foot> _feet = [
  (name: 'host', host: true, marked: false, failure: null, busy: null),
  (
    name: 'host, not sent',
    host: true,
    marked: false,
    failure: RequestFailure.notSent,
    busy: null,
  ),
  (
    name: 'host, leaving',
    host: true,
    marked: false,
    failure: null,
    busy: EndAct.leave,
  ),
  (name: 'guest', host: false, marked: false, failure: null, busy: null),
  (name: 'guest, marked', host: false, marked: true, failure: null, busy: null),
  (
    name: 'guest, not sent',
    host: false,
    marked: true,
    failure: RequestFailure.notSent,
    busy: null,
  ),
  (
    name: 'guest, leaving',
    host: false,
    marked: false,
    failure: null,
    busy: EndAct.leave,
  ),
];

void main() {
  setUpAll(loadAppFonts);

  for (final foot in _feet) {
    testWidgets('the end board\'s foot fits every phone and text size: '
        '${foot.name}', (tester) async {
      addTearDown(tester.view.reset);
      tester.view.devicePixelRatio = 1;
      final results = recordedResults('results_moved_dead_card');
      final viewer = foot.host ? 0 : 1;
      final me = GameOutcome.fromJson(results).seats[viewer].id;
      final wrong = <String>[];
      for (final phone in _phones) {
        for (final text in _texts) {
          await tester.pumpWidget(const SizedBox());
          tester.view.physicalSize = phone;
          await pumpEndBoardOn(
            tester,
            results,
            viewer: viewer,
            host: foot.host,
            hostName: _host,
            scale: text,
            marks: foot.marked ? EndMarks(again: {me}) : EndMarks.none,
            failure: foot.failure,
            busy: foot.busy,
          );
          final at = '${phone.width.toInt()} x$text';
          if (tester.takeException() case final fault?) {
            wrong.add('$at: ${'$fault'.split('\n').first}');
          }
          wrong.addAll(_wrongInFoot(tester, phone).map((w) => '$at: $w'));
        }
      }
      expect(wrong, isEmpty);
    });
  }
}

/// What of the scrap in [e] takes a finger.
Size _hit(Element e) {
  final press = find.descendant(
    of: find.byElementPredicate((other) => identical(other, e)),
    matching: find.byType(GestureDetector),
  );
  return hitArea(press.evaluate().first.renderObject! as RenderBox);
}

List<String> _wrongInFoot(WidgetTester tester, Size phone) {
  final band = find.byType(EndFootBand);
  final glass = Offset.zero & phone;
  final cog = tester.getRect(find.byType(SettingsOpener));
  final buttons = {
    for (final words in [
      EndCopy.playAgain,
      EndCopy.againTag,
      EndCopy.leave,
      BannerCopy.tryAgain,
    ])
      words: find.descendant(
        of: find.descendant(of: band, matching: find.byType(GestureDetector)),
        matching: find.text(words),
      ),
  };
  return [
    for (final cut in truncatedText(tester)) 'cut: $cut',
    if (cog.shortestSide < _finger) 'the cog is $cog',
    for (final e in find.byType(NightScrap).evaluate())
      if (_hit(e) case final hit when hit.shortestSide < _finger)
        '${EndCopy.whatHappened} takes a finger at $hit',
    for (final MapEntry(key: words, value: found) in buttons.entries)
      if (found.evaluate().isNotEmpty)
        ...() {
          final press = tester.getRect(
            find
                .ancestor(of: found, matching: find.byType(GestureDetector))
                .first,
          );
          final seen = tester.getRect(found.first);
          return [
            if (press.shortestSide < _finger) '$words is $press',
            if (glass.intersect(press) != press) '$words is over the edge',
            if (seen.overlaps(cog)) '$words lies under the cog',
            if (tester.renderObject<RenderBox>(found.first) case final box
                when box.size.height < ReadingFloor.caption)
              '$words is set too small',
          ];
        }(),
  ];
}
