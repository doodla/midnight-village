import 'dart:math' as math;
import 'dart:ui';

import '../../../design_system/models/role.dart';
import '../../../design_system/skin/art_set.dart' show TokenId;
import 'end_banner.dart';
import 'end_board_metrics.dart';

// What the end board's plan is made of (`planEndBoard` in `end_board.dart`):
// the cards, their tags, the Hunter's picks, the foot, the whole plan. Plain
// data, in the board's own coordinates (0,0 is its top left).

/// Which paper a card is cut from.
enum EndCardLook { winner, loser, werewolfWon, werewolfLost }

/// A vote tag: [voterId] voted for the card it hangs under.
class EndTag {
  const EndTag({
    required this.voterId,
    required this.name,
    required this.token,
    required this.rect,
    this.column = 0,
  });

  final int voterId;
  final String name;
  final TokenId? token;
  final Rect rect;

  /// Which of the strand's columns it hangs in, from the left.
  final int column;
}

/// One player's card on the board.
class EndCard {
  const EndCard({
    required this.id,
    required this.name,
    required this.token,
    required this.row,
    required this.look,
    required this.face,
    required this.strip,
    required this.dealt,
    required this.won,
    required this.hanged,
    required this.pickedByHunter,
    required this.you,
    required this.lit,
    required this.rect,
    required this.portraitWidth,
    required this.nameWidth,
    required this.angle,
    required this.column,
    required this.tags,
    required this.pin,
    required this.dealtRect,
    required this.ribbonRect,
    required this.sealRect,
    required this.header,
    required this.stripHeight,
    this.wordRect,
    this.crook = 0,
    this.noOne = false,
  });

  /// The id of No one's piece, which no player has.
  static const noOneId = -1;

  final int id;
  final String name;
  final TokenId? token;
  final int row;
  final EndCardLook look;

  /// No one's piece: night-blue paper, the coiled rope for a portrait, the
  /// tags of the votes for no one ([face] and [strip] mean nothing on it).
  final bool noOne;

  /// The portrait: the final role, or the role a Doppelganger copied.
  final RoleId face;

  /// The role on the strip: the final role; "Doppelganger" for a Doppelganger.
  final RoleId strip;

  /// The role dealt, when it is not the one at the end.
  final RoleId? dealt;
  final bool won;

  /// Dead (by the vote or by the Hunter): the ribbon.
  final bool hanged;
  final bool pickedByHunter;
  final bool you;

  /// A living winner: in the lantern's pool.
  final bool lit;

  /// The card, upright, jitter included.
  final Rect rect;
  final double portraitWidth;

  /// The name and its room in the header: the least a card with it is wide.
  final double nameWidth;
  final double angle;

  /// The room across the board the card and its strand have: its slot.
  final Rect column;
  final List<EndTag> tags;
  final Rect? pin;
  final Rect? dealtRect;
  final Rect? ribbonRect;
  final Rect? sealRect;

  /// How tall the name's header and the role's strip are on this phone.
  final double header;
  final double stripHeight;

  /// The vote tag that hangs highest; null when no one voted for them.
  Rect? get firstTag => tags.isEmpty
      ? null
      : tags.map((t) => t.rect).reduce((a, b) => b.top < a.top ? b : a);

  Rect get nameRect => Rect.fromLTWH(rect.left, rect.top, rect.width, header);

  /// Where the name's letters lie: the header less its room each side. A
  /// ribbon pinned to the corner may lie over the header's end, never this.
  Rect get nameText => Rect.fromLTWH(
    rect.left + EndMetrics.nameRoom / 2,
    rect.top,
    math.max(0.0, rect.width - EndMetrics.nameRoom),
    header,
  );

  /// The name's line, less its air: an edge across this cuts the name.
  Rect get nameSet => Rect.fromLTRB(
    rect.left,
    rect.top + EndMetrics.nameAir,
    rect.right,
    rect.top + header - EndMetrics.nameAir,
  );

  Rect get portrait => Rect.fromLTWH(
    rect.left + (rect.width - portraitWidth) / 2,
    rect.top + header,
    portraitWidth,
    EndMetrics.portraitHeight(portraitWidth),
  );

  /// Where its stamp lies on the card, upright ("Go again" while its player
  /// wants another game, "Left the game" once they have left; No one's piece
  /// has none): just under the name. Kept whether a stamp shows or not, so a
  /// mark set or cleared, or a player leaving, never moves anything.
  final Rect? wordRect;

  /// How much more the card leans once its player has left (the same way it
  /// leans): as much as covers nothing, or 0.
  final double crook;

  double get leftAngle => angle + crook;

  /// The role's strip, across the portrait's foot, upright.
  Rect get stripUpright => Rect.fromLTWH(
    rect.left,
    portrait.bottom - stripHeight,
    rect.width,
    stripHeight,
  );

  /// [r], a box on the card, as it lies when the card is turned, either way
  /// it can hang (its tilt, and crooked once its player has left).
  Rect onCard(Rect r) => EndMetrics.turnedAbout(
    r,
    rect.center,
    angle,
  ).expandToInclude(EndMetrics.turnedAbout(r, rect.center, leftAngle));

  /// The role's strip as it lies: a slip or a stamp never covers it.
  Rect get stripRect => onCard(stripUpright);

  /// The stamp as it lies.
  Rect? get wordDrawn => switch (wordRect) {
    null => null,
    final r => onCard(r),
  };

  /// The card as it lies tilted, as a box: its corners turned for real.
  Rect get leaned => EndMetrics.leaned(rect, angle);

  Rect get crookedLeaned => EndMetrics.leaned(rect, leftAngle);

  /// The card either way it can hang.
  Rect get lies => leaned.expandToInclude(crookedLeaned);

  /// This card hung crooked by [by] more once its player has left.
  EndCard crooked(double by) => _with(crook: by);

  EndCard stamped(Rect r) => _with(wordRect: r);

  EndCard _with({double? crook, Rect? wordRect}) => EndCard(
    id: id,
    name: name,
    token: token,
    row: row,
    look: look,
    face: face,
    strip: strip,
    dealt: dealt,
    won: won,
    hanged: hanged,
    pickedByHunter: pickedByHunter,
    you: you,
    lit: lit,
    rect: rect,
    portraitWidth: portraitWidth,
    nameWidth: nameWidth,
    angle: angle,
    column: column,
    tags: tags,
    pin: pin,
    dealtRect: dealtRect,
    ribbonRect: ribbonRect,
    sealRect: sealRect,
    header: header,
    stripHeight: stripHeight,
    wordRect: wordRect ?? this.wordRect,
    crook: crook ?? this.crook,
    noOne: noOne,
  );

  /// The box the ribbon fills as drawn: its paper backing turned by its own
  /// turn (the card's is not its), and its shadow round that.
  Rect? get ribbonDrawn => switch (ribbonRect) {
    null => null,
    final r => EndMetrics.leaned(
      Rect.fromCenter(
        center: r.center,
        width: r.width * EndMetrics.ribbonBacking,
        height: r.height * EndMetrics.ribbonBacking,
      ),
      EndMetrics.ribbonTurn,
    ).inflate(EndMetrics.ribbonShadow),
  };

  /// Everything of this card: the card (either way it hangs), what is pinned
  /// to it and its strand.
  Rect get reach {
    var r = lies;
    for (final part in [dealtRect, ribbonRect, sealRect, pin, wordDrawn]) {
      if (part != null) r = r.expandToInclude(part);
    }
    for (final tag in tags) {
      r = r.expandToInclude(tag.rect);
    }
    return r;
  }
}

/// The Hunter's second death: a red twine from [hunter] to [pick] and a slip
/// hung under it.
class EndPick {
  const EndPick({
    required this.hunterId,
    required this.pickId,
    required this.hunterName,
    required this.slip,
  });

  final int hunterId;
  final int pickId;
  final String hunterName;
  final Rect slip;
}

/// The foot, by who this phone is.
class EndFoot {
  const EndFoot({
    required this.host,
    required this.whatHappened,
    required this.hostName,
  });

  /// Whose foot: the host's amber "Play again" or a guest's mark (both with
  /// "Leave").
  final bool host;

  /// There is a night to replay (the results carry its timeline).
  final bool whatHappened;

  /// A guest's line of who starts the next game: null when the host is
  /// not at the table.
  final String? hostName;
}

/// The whole settled board for one phone.
class EndBoardPlan {
  const EndBoardPlan({
    required this.banner,
    required this.cards,
    required this.rows,
    required this.picks,
    required this.centre,
    required this.foot,
    required this.screen,
    required this.boardWidth,
    required this.boardTop,
    required this.viewHeight,
    required this.boardHeight,
    required this.scrolls,
    required this.growth,
    required this.lantern,
    required this.light,
    required this.nobodyHanged,
    required this.initialScroll,
    this.fit = EndFit.loose,
    this.refused = const [],
    this.nightOnly,
    this.nightMore = 0,
    this.roleWords = const {},
  });

  final EndBanner banner;

  /// In the order they are laid out: the living winners, the living losers,
  /// the dead (the vote's, then the Hunter's pick); No one's piece first of
  /// the dead when nobody hanged, else last.
  final List<EndCard> cards;

  /// Indexes into [cards], a row each, left to right.
  final List<List<int>> rows;

  /// The Hunter's picks: one per Hunter the vote took who took someone.
  final List<EndPick> picks;

  /// The three cards nobody held, as they ended.
  final List<RoleId> centre;
  final EndFoot foot;
  final Size screen;
  final double boardWidth;

  /// Where the board's top lies on the screen.
  final double boardTop;

  /// The height of the board's window: from [boardTop] to the foot's top
  /// (its torn lip lies over the last [EndMetrics.lip] of it).
  final double viewHeight;

  /// The board's own height: [viewHeight] when it fits, taller when it scrolls.
  final double boardHeight;
  final bool scrolls;

  /// How much the cards grew (1 to 1.3).
  final double growth;
  final Rect lantern;
  final Offset light;
  final bool nobodyHanged;

  /// Where the board stands scrolled when the screen opens: 0, or as far as
  /// brings the hanged into view (a short phone, a big table).
  final double initialScroll;

  /// How hard this board worked to fit its window (`EndFit`): with six
  /// players or fewer, the loosest step that fits, else the tightest whose
  /// pieces cover nothing.
  final EndFit fit;

  /// The tighter steps it tried and did not take, because something hung on
  /// a card would cover another card, a name or a tag there (the rules test
  /// reads them: a board that scrolls gave up nothing it could have given).
  final List<EndBoardPlan> refused;

  /// The board the night replays on, where it is not this one ([atNight]):
  /// without No one's piece, or in a taller window ([nightMore]).
  final EndBoardPlan? nightOnly;

  /// How much of [viewHeight] is the night's alone: a board that scrolls has
  /// the room of the line in the foot while the night plays.
  final double nightMore;

  /// How wide each role's words are on a strip at this phone's text size: a
  /// middle card lifted onto the board at night is as wide as its own.
  final Map<RoleId, double> roleWords;

  /// The board the night replays on: the players' cards, where they lie.
  EndBoardPlan get atNight => nightOnly ?? this;

  EndCard card(int id) => cards.firstWhere((c) => c.id == id);

  /// What a card's winners are lit by: the living winners.
  Iterable<EndCard> get pool => cards.where((c) => c.lit);

  /// How much of the board is under the foot's lip at scroll 0.
  double get seenAtTop => viewHeight - EndMetrics.lip;
}
