// The talk's deck arrives whole (#265): in the filmed bot games the dawn
// showed blank paper tiles and the portraits filled in pile by pile, and the
// sigils were plain discs for a frame. Nothing more is decoded at start: the
// night decodes the dawn's pictures (`ArtAhead`), one a frame. After a night
// long enough for that, the talk's first frame has every pile's portrait and
// every tag's sigil, on four phones at three pixel ratios and three text
// sizes. A night cut short is a dawn no worse than with nothing decoded
// ahead: the run only waits on the talk's own pictures until they are in.
//
// Each ratio with each Werewolf is one long test, so they are dealt over
// [talkDeckParts] parts, one test file each (`talk_deck_whole_1of5_test.dart`
// ...), which run side by side.

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/primitives/art_precache.dart';
import 'package:midnight_village/design_system/primitives/countdown.dart';
import 'package:midnight_village/design_system/primitives/deck_pile.dart';
import 'package:midnight_village/design_system/primitives/name_tag.dart';
import 'package:midnight_village/design_system/night/night_board.dart';
import 'package:midnight_village/design_system/skin/art_set.dart';
import 'package:midnight_village/design_system/skin/skin_id.dart';
import 'package:midnight_village/design_system/skin/werewolf_portrait.dart';
import 'package:midnight_village/design_system/skin_loader.dart';
import 'package:midnight_village/design_system/teach/learned_store.dart';
import 'package:midnight_village/features/game/domain/game_me.dart';
import 'package:midnight_village/features/game/domain/screen_table.dart';
import 'package:midnight_village/features/game/presentation/shell/art_ahead.dart';
import 'package:midnight_village/features/game/presentation/shell/talk_screen.dart';

import '../../../helpers/component_sheet.dart' show learnedOverrides;
import '../../../helpers/contract/contract_samples.dart';
import '../../../helpers/pump_skinned.dart';
import '../../../helpers/shell_setup.dart';

const _phones = [
  Size(320, 568),
  Size(360, 640),
  Size(390, 844),
  Size(412, 915),
];
const _texts = [1.0, 1.3, 1.6];

/// A Pixel's ratio (the owner's phone), a common Samsung's and a 3x phone's.
const _ratios = [2.625, 2.75, 3.0];

List<String> get _talks => [
  for (final sample in ContractSamples.index)
    if (sample.path == '/onuw/games/{game_id}/me/' &&
        ContractSamples.map(sample.name)['phase'] == 'discussion')
      sample.name,
];

/// The pictures under [of] that have not got their image on this frame.
List<String> _blank(WidgetTester tester, Finder of) => [
  for (final e
      in find.descendant(of: of, matching: find.byType(Image)).evaluate())
    if (find
        .descendant(
          of: find.byWidget(e.widget),
          matching: find.byType(RawImage),
        )
        .evaluate()
        .every((r) => (r.widget as RawImage).image == null))
      '${(e.widget as Image).image}',
];

/// Pictures decoded or decoding, by the cache's count.
int _held() => imageCache.currentSize + imageCache.pendingImageCount;

/// A night long enough: [uses] decoded as the shell decodes them at night
/// (paced), a frame drawn between real slices of time until the run is done.
/// No frame starts more than one decode.
Future<void> _night(
  WidgetTester tester,
  List<(ArtImage, Size)> uses,
  double ratio,
) async {
  var done = false;
  await tester.runAsync(() async {
    precacheArt(
      uses,
      devicePixelRatio: ratio,
      bundle: rootBundle,
      paced: true,
    ).whenComplete(() => done = true).ignore();
  });
  var held = _held();
  for (var frame = 0; !done; frame++) {
    expect(frame, lessThan(2000), reason: 'the night\'s decodes never ended');
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 2)),
    );
    await tester.pump();
    expect(
      _held() - held,
      lessThanOrEqualTo(1),
      reason: 'frame $frame started more than one decode',
    );
    held = _held();
  }
}

/// How many parts the runs are dealt over.
const talkDeckParts = 5;

/// The `main` of part [part] (1 to [talkDeckParts]).
void runTalkDeckWhole(int part) {
  var dealt = 0;
  bool mine() => dealt++ % talkDeckParts == part - 1;
  final skin = SkinId.fallback.skin;
  final names = _talks;

  // In every part: each one's runs stand on it.
  test('the recorded talks hold several decks', () {
    expect(names.length, greaterThan(3));
  });

  for (final ratio in _ratios) {
    for (final wolf in WerewolfPortrait.values) {
      if (!mine()) continue;
      testWidgets('at ${ratio}x with the ${wolf.name} Werewolf, after the '
          'night the dawn draws every portrait and sigil on its first frame', (
        tester,
      ) async {
        tester.view.devicePixelRatio = ratio;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        for (final name in names) {
          final me = GameMe.fromJson(ContractSamples.map(name));
          // Nothing an earlier talk decoded counts: the start's, then this
          // game's night.
          imageCache
            ..clear()
            ..clearLiveImages();
          await tester.runAsync(
            () => SkinLoader(
              bundle: rootBundle,
              devicePixelRatio: () => ratio,
            ).prepare(skin),
          );
          await pumpSkinned(tester, const SizedBox());
          await _night(
            tester,
            ArtAhead.of(AppScreen.nightBoard, me, skin, wolf),
            ratio,
          );
          for (final phone in _phones) {
            for (final text in _texts) {
              tester.view.physicalSize = phone * ratio;
              tester.platformDispatcher.textScaleFactorTestValue = text;
              final where =
                  '$name, ${phone.width.round()}x'
                  '${phone.height.round()} at ${ratio}x, text $text';
              await pumpSkinned(tester, const SizedBox());
              await pumpSkinned(
                tester,
                ProviderScope(
                  overrides: learnedOverrides({...Cue.values}),
                  child: WerewolfPortraitScope(
                    portrait: wolf,
                    child: TalkView(
                      me: me,
                      clock: Countdown.held(192),
                      onReady: () {},
                    ),
                  ),
                ),
              );
              expect(
                find.byType(DeckPile),
                findsNWidgets(me.deck.length),
                reason: '$where: the deck is not on the first frame',
              );
              expect(
                _blank(tester, find.byType(DeckPile)),
                isEmpty,
                reason: '$where: a pile is drawn before its portrait',
              );
              expect(
                _blank(tester, find.byType(NameTag)),
                isEmpty,
                reason: '$where: a tag is drawn before its sigil',
              );
            }
          }
        }
      });
    }
  }

  if (!mine()) return;
  testWidgets('a night cut short (everyone acts at once): the night has '
      'begun its decodes, the deck is on the dawn\'s first frame and the '
      'talk is whole once its own pictures are in, as with none ahead', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844) * 2.625;
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.reset);
    imageCache
      ..clear()
      ..clearLiveImages();
    var started = 0;
    debugPacedDecode = (_) => started++;
    addTearDown(() => debugPacedDecode = null);

    final s = await ShellSetup.pump(
      tester,
      recordedMe('me_choose_prompt_villager'),
      learned: const {Cue.hold},
      before: (s) => s.answerNightResultsSeen(),
    );
    await s.settle(tester);
    expect(find.byType(NightBoard), findsOneWidget);
    for (var i = 0; i < 20 && started == 0; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump();
    }
    expect(started, 1, reason: 'the night opened and decoded nothing ahead');

    final talkMe = recordedMe('me_discussion_choose_villager');
    s.answerMe(talkMe);
    s.resume();
    for (var i = 0; i < 40 && find.byType(TalkScreen).evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 5));
    }
    await tester.pump();
    expect(
      find.byType(DeckPile),
      findsNWidgets(GameMe.fromJson(talkMe).deck.length),
      reason: 'the deck is not on the dawn\'s first frame',
    );
    for (var frame = 0; ; frame++) {
      if (_blank(tester, find.byType(DeckPile)).isEmpty &&
          _blank(tester, find.byType(NameTag)).isEmpty) {
        break;
      }
      expect(frame, lessThan(2000), reason: 'the talk never became whole');
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 2)),
      );
      await tester.pump();
    }
    await s.close(tester);
  });
}
