// Guard file: a change here needs its line in the pull request (tool/guard_edits.py).
// The end board opens on its art: every file a catalogue state of screen 10
// (12-end-*, at rest: not a reveal's or the night's replay frames) paints is
// one the vote (09) warmed while it was up (EndBoardArt.warm), or one read
// before the game's end: the roles' portraits (secretArt, every Werewolf's),
// 04's village (the shell warms it when it first shows, and the change to
// the board passes through it) and the players' sigils (on 02 for every
// seat). A file first read when
// the board opens was the empty sky the owner's phone showed (the banner,
// roof and lantern arriving piece by piece).
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/primitives/art_precache.dart';
import 'package:midnight_village/design_system/skin/art_set.dart';
import 'package:midnight_village/design_system/skin/skin.dart';
import 'package:midnight_village/design_system/skin/werewolf_portrait.dart';
import 'package:midnight_village/features/game/presentation/end/end_board_art.dart';

import '../../test_screens/screen_catalogue.dart';

const _vote = '09-vote';

const _fix =
    'Fix: list it where EndBoardArt.files takes it from (the dawn\'s layers, '
    'SliceArt.all, EndArt.pictures; '
    'frontend/lib/features/game/presentation/end/end_board_art.dart), and '
    'keep VoteView calling EndBoardArt.warm when it opens.';

String? _path(ImageProvider provider) => switch (provider) {
  ResizeImage(:final imageProvider) => _path(imageProvider),
  ExactAssetImage(:final assetName) => assetName,
  AssetImage(:final assetName) => assetName,
  _ => null,
};

/// Every file the screen shown paints, by path.
Set<String> _painted(WidgetTester tester) => {
  for (final e in find.byType(Image).evaluate())
    ?_path((e.widget as Image).image),
  for (final e in find.byType(DecoratedBox).evaluate())
    if ((e.widget as DecoratedBox).decoration case BoxDecoration(
      image: DecorationImage(:final image),
    ))
      ?_path(image),
};

/// [entry] at rest on a tree of its own: the shell of the state shown before
/// would otherwise go on to it through its scene, and paint that.
Future<void> _show(WidgetTester tester, ScreenEntry entry) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await entry.build!(tester);
  for (var i = 0; i < (entry.frames ?? 10); i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  final vote = screenCatalogue.firstWhere((e) => e.id == _vote);
  final ends = [
    for (final e in screenCatalogue)
      if (e.build != null &&
          e.id.startsWith('12-end') &&
          !e.id.contains('-reveal-') &&
          !e.id.contains('-night-'))
        e,
  ];

  test('the catalogue has end board states to hold', () {
    expect(ends, isNotEmpty);
  });

  for (final end in ends) {
    testWidgets('${end.id}: its art was warmed by $_vote', (tester) async {
      final warmed = <String>{};
      EndBoardArt.debugWarmed = warmed.addAll;
      addTearDown(() => EndBoardArt.debugWarmed = null);
      await _show(tester, vote);
      final skin = tester.element(find.byType(Image).first).skin;
      final art = skin.art;
      final early = {
        for (final wolf in WerewolfPortrait.values)
          for (final (picture, _) in secretArt(skin, wolf: wolf)) picture.path,
        for (final layer in art.layeredScene(LayeredSceneId.nightVillage).files)
          art.layer(LayeredSceneId.nightVillage, layer).path,
        for (final token in TokenId.values) art.token(token).path,
      };
      await _show(tester, end);
      final late = _painted(tester).difference({...warmed, ...early});
      expect(
        late,
        isEmpty,
        reason:
            'frontend/lib/features/game/presentation/end/end_board_art.dart: '
            '${end.id} paints ${late.join(', ')} at rest, which $_vote did '
            'not warm: the board would open without it. $_fix',
      );
    });
  }
}
