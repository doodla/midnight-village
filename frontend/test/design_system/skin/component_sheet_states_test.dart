import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/copy/copy.dart';
import 'package:midnight_village/design_system/faces/held_face.dart';
import 'package:midnight_village/design_system/night/night_story_view.dart';

import '../../helpers/component_sheet.dart';

// The sheet's screen pages reach the state they are named for, driven the way
// a player would: a page that silently shows an earlier state would let the
// contrast, fit and amber tests (and the cold-read pack) judge the wrong
// picture.

/// A phone, as the gallery draws it.
void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

void main() {
  final shows = <ComponentPage, List<String>>{
    ComponentPage.actionPicked: ['See Cleo'],
    ComponentPage.actionOneMore: [NightCopy.chooseMore],
    ComponentPage.actionTwoPicks: ['See Left, Right'],
    ComponentPage.actionChosen: [NightCopy.chosen],
    ComponentPage.actionNotSent: [BannerCopy.tryAgain],
    ComponentPage.talkHeld: [RoleCopy.askAround],
    ComponentPage.talkRobber: [
      "You took Ana's card and became the Seer. You didn't do its night action.",
    ],
    ComponentPage.talkLoneWerewolf: ['No other player started as a Werewolf.'],
    ComponentPage.talkDrunk: ['You took the middle card, unseen.'],
    ComponentPage.talkDoppelganger: [
      'You became a Seer, then saw 2 center cards.',
    ],
    ComponentPage.actionFollowUpHeld: [NightCopy.youAreNow, RoleCopy.seerNight],
    ComponentPage.voteLocked: ['1 of 5 voted'],
  };
  for (final MapEntry(key: page, value: words) in shows.entries) {
    testWidgets('${page.name} shows ${words.join(', ')}', (tester) async {
      _phone(tester);
      await pumpComponentPage(tester, page, page.grounds.single);
      for (final word in words) {
        expect(
          find.text(word, findRichText: true),
          findsOneWidget,
          reason: word,
        );
      }
    });
  }

  testWidgets('held pages show a face', (tester) async {
    _phone(tester);
    for (final page in [ComponentPage.cardHeld, ComponentPage.actionHeld]) {
      await pumpComponentPage(tester, page, page.grounds.single);
      expect(find.byType(HeldFace), findsOneWidget, reason: page.name);
    }
    // My night held is the night's picture story.
    await pumpComponentPage(
      tester,
      ComponentPage.talkHeld,
      ComponentPage.talkHeld.grounds.single,
    );
    expect(find.byType(NightStoryView), findsOneWidget);
  });
}
