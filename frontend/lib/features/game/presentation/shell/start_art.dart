import '../../../../design_system/skin/card_back.dart';
import '../../../../design_system/skin/skin_id.dart';
import '../../../../design_system/skin/werewolf_portrait.dart';
import '../../../../design_system/skin_loader.dart';
import '../../../lobby/presentation/last_seat.dart';
import 'art_ahead.dart';

/// The pictures the app gets ready as it opens (`main`, and the tests of a
/// slow line): 01's, the emblems of the table this phone may soon sit at
/// ([ArtAhead.table]), then what secrets show. A phone that reopens at a waiting
/// table asks for the table before any but the first: nothing here stands in
/// front of that. One that was in a game asks for no emblem: its card comes
/// first, with that game's card back, so a restart has it before the table is
/// even named.
Future<void> startArt({SkinLoader? loader, Future<void>? opening}) {
  final skin = SkinId.fallback.skin;
  return (loader ?? SkinLoader()).prepare(
    skin,
    opening: opening,
    back: CardBack.forGame(LastSeat.openingGame),
    wolf: WerewolfPortrait.forGame(LastSeat.openingGame),
    soon: LastSeat.openingGame == null
        ? ArtAhead.table(skin, practice: false)
        : const [],
    before: () => LastSeat.tableUnasked,
  );
}
