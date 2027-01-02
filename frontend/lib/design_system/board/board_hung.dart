import 'package:flutter/widgets.dart';

import '../copy/copy.dart';
import '../faces/face_content.dart';
import '../night/night_pick.dart';
import '../night/night_turn.dart';
import '../skin/art_set.dart';
import '../skin/skin.dart';
import '../teach/cue_wave.dart';
import 'board_card.dart';
import 'board_pictures.dart';
import 'board_places.dart';
import 'board_sign.dart';
import 'pick_card.dart';

/// What hangs on the cloth: everyone's card and name, and where.
@immutable
class Hung {
  const Hung({
    required this.places,
    required this.names,
    required this.friends,
    required this.back,
    required this.tokens,
  });

  final BoardPlaces places;

  /// Everyone, the viewer last, as [places] has them; [names] and [tokens] too.
  final List<NightSeat> friends;
  final List<BoardName> names;
  final List<ArtImage?> tokens;

  /// The back every card shows.
  final ArtImage back;

  int get own => friends.length - 1;

  /// The other friends and the center.
  Iterable<Widget> others(
    BuildContext context,
    NightTurn turn, {
    required bool teaching,
    required ValueChanged<NightPick> onTap,
  }) sync* {
    final last = friends.length - 1;
    var index = 0;
    Widget card(NightPick pick, Widget Function(Widget back) on) {
      final piece = BoardPiece(
        back,
        shape: PieceShape.card,
        shade: shadeIn(turn, pick),
      );
      return CueWave(
        play: teaching,
        index: index++,
        distance: CueWave.boardLift,
        child: turn.fidget(pick, on(piece)),
      );
    }

    // A place for a finger: [touch] and, for a friend, their sign as well.
    Widget place(
      String name,
      NightPick pick,
      Rect at,
      double tilt, {
      required Rect touch,
      int? friend,
    }) {
      final its = friend == null ? null : signAt(friend);
      final box = its == null ? touch : touch.expandToInclude(its);
      Rect within(Rect of) => of.shift(-box.topLeft);
      return Positioned.fromRect(
        rect: box,
        child: BoardTouch(
          name,
          picked: turn.picks.contains(pick),
          hint: turn.hintOf(pick),
          onTap: () => onTap(pick),
          builder: (press) => Stack(
            clipBehavior: Clip.none,
            fit: StackFit.expand,
            children: [
              IgnorePointer(
                child: card(
                  pick,
                  (back) => PickCard(
                    at: within(at),
                    press: press,
                    picked: turn.picks.contains(pick),
                    lift: places.lift,
                    tilt: tilt,
                    child: back,
                  ),
                ),
              ),
              if (friend != null && its != null)
                Positioned.fromRect(
                  rect: within(its),
                  child: sign(context, friend),
                ),
              Positioned.fromRect(
                rect: within(touch),
                child: const ColoredBox(color: Color(0x00000000)),
              ),
            ],
          ),
        ),
      );
    }

    for (var i = 0; i < last; i++) {
      yield place(
        friends[i].name,
        PlayerPick(friends[i].id),
        places.cardAt(i),
        BoardPlaces.tilt(i),
        touch: places.touchAt(i),
        friend: i,
      );
    }
    for (var i = 0; i < 3; i++) {
      yield place(
        centerName(i),
        CenterPick(i),
        places.centerAt(i),
        BoardPlaces.centerTilt(i),
        touch: places.touchCenter(i),
      );
    }
    final words = places.centerWords;
    for (final (said, size, at) in [
      for (var i = 0; i < 3; i++) (centerName(i), words.size, words.at(i)),
      if (places.centerSign case final sign?)
        (NightCopy.centerLabel, places.names.size, sign),
    ]) {
      yield Positioned.fromRect(
        rect: at,
        child: IgnorePointer(
          child: RepaintBoundary(
            child: CenterSign(
              said,
              size: size,
              paper: signPaper(context.skin, at.size),
            ),
          ),
        ),
      );
    }
  }

  /// Where a card or a name hangs.
  List<Rect> get taken => [
    for (var i = 0; i < 3; i++) places.centerAt(i),
    for (var i = 0; i < friends.length; i++) ...[places.cardAt(i), signAt(i)],
  ];

  Rect signAt(int friend) => places.signAt(friend, names[friend].width);

  Widget sign(BuildContext context, int friend) => ExcludeSemantics(
    child: RepaintBoundary(
      child: BoardSign(
        name: names[friend],
        own: friend == own,
        paper: friend == own
            ? BoardPiece(
                BoardPictures.own(context.skin.art),
                shape: PieceShape.signs.first,
              )
            : signPaper(context.skin, signAt(friend).size),
        token: tokens[friend],
      ),
    ),
  );

  static Shade shadeIn(NightTurn turn, NightPick pick) => !turn.dims(pick)
      ? Shade.none
      : turn.picking && turn.widget.prompt!.rule.canPick(pick)
      ? Shade.instead
      : Shade.shut;
}

/// The places and the names on them, worked out again only for another screen,
/// table or text size.
class HungPlaces {
  (Size, List<NightSeat>, int?, double, double, Skin)? _for;
  late BoardPlaces _places;
  late List<BoardName> names;

  /// [friends] with the viewer, [selfId], last; empty while the board waits.
  BoardPlaces of(
    BuildContext context,
    Size size, {
    required List<NightSeat> friends,
    required int? selfId,
  }) {
    final waits = friends.isEmpty;
    final skin = context.skin;
    final text = MediaQuery.textScalerOf(context).scale(1);
    final inset = MediaQuery.paddingOf(context).top;
    final from = (size, friends, selfId, text, inset, skin);
    if (_for != from) {
      _for = from;
      final said = [
        for (final seat in friends)
          seat.id == selfId ? NightCopy.you : seat.name,
      ];
      final longest = BoardName.longest(said, skin);
      _places = BoardPlaces(
        size: size,
        friends: waits ? 3 : friends.length,
        textScale: text,
        inset: inset,
        longestName: longest.whole,
        longestLine: longest.line,
        written: waits ? null : BoardName.linesOf(said, skin),
      );
      names = [
        for (final (i, name) in said.indexed)
          BoardName.of(name, skin, _places.names, own: friends[i].id == selfId),
      ];
    }
    return _places;
  }
}
