import 'dart:ui' as ui;

import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';

import '../../../../design_system/board/board_host.dart';
import '../../../../design_system/board/board_hour.dart';
import '../../../../design_system/board/board_pictures.dart';
import '../../../../design_system/board/board_places.dart';
import '../../../../design_system/board/board_sign.dart' show BoardName;
import '../../../../design_system/board/board_words.dart';
import '../../../../design_system/board/end_pieces.dart';
import '../../../../design_system/copy/copy.dart';
import '../../../../design_system/layout/space.dart';
import '../../../../design_system/primitives/notice.dart';
import '../../../../design_system/primitives/pending.dart' show RequestFailure;
import '../../../../design_system/skin/art_set.dart';
import '../../../../design_system/skin/end_art.dart';
import '../../../../design_system/skin/skin.dart';
import '../../../../design_system/skin/werewolf_portrait.dart';
import '../../domain/end_bold_banner.dart';
import '../../domain/end_bold_foot.dart';
import '../../domain/end_bold_numbers.dart';
import '../../domain/end_bold_plan.dart';
import '../../domain/end_bold_result.dart';
import '../../domain/end_bold_rope.dart';
import '../../domain/end_bold_spoken.dart';
import '../../domain/end_story.dart';
import '../../domain/game_outcome.dart';
import 'bold_end_banner.dart';
import 'bold_end_cards.dart';
import 'bold_end_foot.dart';
import 'bold_end_measure.dart';
import 'bold_end_names.dart';
import 'bold_end_rope.dart';
import 'end_foot.dart' show EndAct;
import 'end_own_line.dart';
import 'end_words.dart';

/// The end of the game on the painted village board, at rest: every card face
/// up in its friend's place, who was hanged, who won, and each vote as an arrow
/// from the one who gave it. It takes what `EndBoardView` takes, and stands in
/// its place where the painted board is on.
///
/// Everything that will move by itself is a widget of its own over one plan
/// ([BoldEndPlan]), and none of them is read aloud: [_Spoken] says it all in
/// the order of today's end ([EndRead]).
class BoldEndView extends StatefulWidget {
  const BoldEndView({
    super.key,
    required this.outcome,
    required this.viewerId,
    required this.isHost,
    required this.hostName,
    required this.marks,
    required this.newGame,
    required this.busy,
    required this.failure,
    required this.onTryAgain,
    required this.onPlayAgain,
    required this.onLeave,
    required this.onMark,
    required this.onStory,
    this.onSettings,
  });

  final GameOutcome outcome;
  final int viewerId;
  final bool isHost;

  /// Null: nobody there to start, and nothing is said about it.
  final String? hostName;
  final EndMarks marks;
  final bool newGame;
  final EndAct? busy;
  final RequestFailure? failure;
  final VoidCallback onTryAgain;
  final VoidCallback onPlayAgain;
  final VoidCallback onLeave;
  final VoidCallback onMark;
  final ValueChanged<bool> onStory;
  final VoidCallback? onSettings;

  @override
  State<BoldEndView> createState() => _BoldEndViewState();
}

class _BoldEndViewState extends State<BoldEndView> {
  late BoldResult _result = BoldResult(widget.outcome, widget.viewerId);
  late EndStory? _story = endStoryOf(widget.outcome);
  final _own = OwnLinePlan();
  BoldEndType? _type;
  (Object, _Laid)? _laid;

  @override
  void didUpdateWidget(BoldEndView old) {
    super.didUpdateWidget(old);
    if (old.outcome == widget.outcome && old.viewerId == widget.viewerId) {
      return;
    }
    _result = BoldResult(widget.outcome, widget.viewerId);
    _story = endStoryOf(widget.outcome);
  }

  BoldEndType _typeOf(Skin skin) => switch (_type) {
    final type? when identical(type.skin, skin) => type,
    _ => _type = BoldEndType(skin),
  };

  String? get _starts => widget.isHost
      ? EndCopy.youStart
      : switch (widget.hostName) {
          final host? => EndCopy.hostStarts.fill({'host': host}),
          null => null,
        };

  _Laid _layOut(BuildContext context, Size size) {
    final type = _typeOf(context.skin);
    final text = MediaQuery.textScalerOf(context).scale(1);
    final inset = MediaQuery.paddingOf(context).top;
    final key = (size, text, inset, type, _result, _starts);
    if (_laid case (final kept, final laid) when kept == key) return laid;
    final longest = BoardName.longest([
      for (final (i, s) in _result.seats.indexed)
        i == _result.viewer ? NightCopy.you : s.seat.name,
    ], context.skin);
    final places = BoardPlaces(
      size: size,
      friends: _result.seats.length,
      textScale: text,
      longestName: longest.whole,
      longestLine: longest.line,
      inset: inset,
    );
    final laid = _Laid(
      type: type,
      board: BoldEndPlan(
        places,
        _result,
        names: type.names,
        measure: type.wide,
      ),
      banner: BoldBannerPlan(
        places,
        _result.sayings,
        type.wide,
        textScale: text,
      ),
      foot: BoldFootPlan(places, type.wide, textScale: text, starts: _starts),
      hank: _result.hanged.isEmpty
          ? boldHank(places, BoardEndPiece.hank.pixels)
          : null,
    );
    _laid = (key, laid);
    return laid;
  }

  ArtImage _bannerArt(ArtSet art) => switch (_result.paper) {
    BoldPaper.village => art.end.piece(EndPiece.banner),
    BoldPaper.red => art.end.piece(EndPiece.bannerRed),
    BoldPaper.plain => BoardEndPiece.bannerPlain.art(art),
  };

  List<ArtImage> _pictures(BuildContext context) {
    final art = context.skin.art;
    return [
      for (final piece in BoardEndPiece.values) piece.art(art),
      _bannerArt(art),
      for (final shape in PieceShape.titles) shape.art(art, 'title'),
      ...{for (final s in _result.seats) ?s.seat.token}.map(art.token),
      ...{
        for (final s in _result.seats) s.plays,
        ..._result.centre,
      }.map(context.roleArt),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final pictures = _pictures(context);
    return BoardStage(
      hour: BoardHour.sunset,
      pictures: pictures,
      child: Builder(
        builder: (context) => Offstage(
          offstage: !BoardHost.of(context).has(pictures),
          child: LayoutBuilder(
            builder: (context, room) =>
                _layer(context, _layOut(context, room.biggest)),
          ),
        ),
      ),
    );
  }

  Widget _layer(BuildContext context, _Laid laid) {
    final art = context.skin.art;
    final view = BoardHost.of(context);
    final (plan, type) = (laid.board, laid.type);
    final front = view[PieceShape.card.art(art, 'front')];
    final rope = view[BoardEndPiece.rope.art(art)];
    final last = _result.seats.length;
    final marks = widget.marks;

    Widget at(Rect box, Widget child, {double turn = 0}) => Positioned.fromRect(
      rect: box,
      child: Transform.rotate(
        angle: turn,
        child: RepaintBoundary(child: child),
      ),
    );

    BoldEndCard card(BoldCard card, {Rect? hole}) => BoldEndCard(
      card: card,
      type: type,
      front: front,
      portrait: view[context.roleArt(card.role)],
      hole: hole,
    );

    Widget name(int i) {
      final place = plan.names[i];
      final amber = i == _result.viewer && !place.dead;
      final shape = amber
          ? PieceShape.signs.first
          : PieceShape.nearest(PieceShape.signs, place.paper.size);
      return at(
        place.paper,
        BoldEndName(
          place: place,
          type: type,
          paper: view[shape.art(art, amber ? 'own' : 'sign')],
          shape: shape,
          token: _token(context, i),
        ),
      );
    }

    return Stack(
      clipBehavior: Clip.none,
      children: [
        ExcludeSemantics(
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              if (laid.hank case final hank?)
                at(
                  hank,
                  RawImage(
                    image: view[BoardEndPiece.hank.art(art)],
                    fit: BoxFit.fill,
                    filterQuality: FilterQuality.medium,
                  ),
                ),
              for (final r in plan.ropes)
                at(r.strip, BoldEndStrip(rope: r, picture: rope)),
              // The outer cards' words reach over the middle card.
              for (final i in const [1, 0, 2])
                at(
                  plan.middle[i].box,
                  card(plan.middle[i]),
                  turn: plan.middle[i].tilt,
                ),
              for (final r in plan.ropes)
                at(
                  r.ring,
                  BoldEndRing(rope: r, picture: rope),
                  turn: r.tilt,
                ),
              for (final (i, c) in plan.cards.indexed)
                at(
                  c.box,
                  card(c, hole: _result.wasShot(i) ? plan.hole(i) : null),
                  turn: c.tilt,
                ),
              for (var i = 0; i < last; i++)
                if (_result.seats[i].won)
                  at(
                    plan.sprig(i),
                    BoldEndSprig(
                      sprig: view[BoardEndPiece.sprig.art(art)],
                      leftward: plan.leftward(i),
                    ),
                  ),
              for (var i = 0; i < last; i++)
                if (plan.names[i].arrow case final arrow?)
                  at(
                    arrow.box,
                    BoldEndArrow(
                      arrow: arrow,
                      nameSize: plan.names[i].textSize,
                      type: type,
                      token: _token(context, _result.votes[i]?.seat),
                    ),
                  ),
              for (var i = 0; i < last; i++) name(i),
              for (final (i, s) in _result.seats.indexed)
                if (marks.gone(s.seat.id) || marks.marked(s.seat.id))
                  _stamp(plan, type, i, gone: marks.gone(s.seat.id), at: at),
              at(
                laid.banner.box,
                BoldEndBanner(
                  plan: laid.banner,
                  type: type,
                  paper: view[_bannerArt(art)],
                  red: _result.paper == BoldPaper.red,
                ),
              ),
            ],
          ),
        ),
        Positioned.fill(
          child: _Spoken(
            laid: laid,
            result: _result,
            marks: marks,
            own: _own
                .of(
                  context,
                  outcome: widget.outcome,
                  story: _story,
                  viewerId: widget.viewerId,
                  width: plan.places.size.width,
                )
                ?.spoken,
          ),
        ),
        Positioned.fill(child: EndRead.foot.part(_foot(laid))),
        if (widget.failure case final failure?)
          Positioned(
            left: Space.sm,
            right: Space.sm,
            bottom: plan.places.foot + Space.xs,
            child: EndRead.foot.part(
              Notice(
                message: failure.words,
                action: failure.canRetry ? BannerCopy.tryAgain : null,
                onAction: failure.canRetry ? widget.onTryAgain : null,
              ),
            ),
          ),
      ],
    );
  }

  Widget _foot(_Laid laid) => BoldEndFoot(
    plan: laid.foot,
    type: laid.type,
    busy: widget.busy,
    marked: !widget.isHost && widget.marks.marked(widget.viewerId),
    startsShown: !widget.newGame,
    onLeave: widget.onLeave,
    onPlayAgain: widget.isHost ? widget.onPlayAgain : widget.onMark,
    onWhatHappened: _story == null ? null : () => widget.onStory(true),
    onSettings: widget.onSettings,
  );

  Widget _stamp(
    BoldEndPlan plan,
    BoldEndType type,
    int friend, {
    required bool gone,
    required Widget Function(Rect box, Widget child, {double turn}) at,
  }) => at(
    plan.stamp(friend, BoldEndStamp.size(type, gone: gone)),
    BoldEndStamp(type: type, gone: gone),
    turn: friend.isEven ? -BoldEnd.stampTurn : BoldEnd.stampTurn,
  );

  ui.Image? _token(BuildContext context, int? friend) =>
      switch (friend == null ? null : _result.seats[friend].seat.token) {
        final token? => BoardHost.of(context)[context.skin.art.token(token)],
        null => null,
      };
}

class _Laid {
  const _Laid({
    required this.type,
    required this.board,
    required this.banner,
    required this.foot,
    required this.hank,
  });

  final BoldEndType type;
  final BoldEndPlan board;
  final BoldBannerPlan banner;
  final BoldFootPlan foot;

  /// The coiled rope, where nobody hanged and there is room.
  final Rect? hank;
}

/// What a screen reader hears of the board, where each thing is seen: the
/// banner, what the night did to the viewer's own card, every friend in seat
/// order with who voted for them, the votes for no one, the center cards.
class _Spoken extends StatelessWidget {
  const _Spoken({
    required this.laid,
    required this.result,
    required this.marks,
    required this.own,
  });

  final _Laid laid;
  final BoldResult result;
  final EndMarks marks;
  final String? own;

  @override
  Widget build(BuildContext context) {
    final plan = laid.board;
    Widget says(Rect at, String words, {double? order, bool header = false}) =>
        Positioned.fromRect(
          rect: at,
          child: Semantics(
            container: true,
            header: header,
            sortKey: order == null ? null : OrdinalSortKey(order),
            label: words,
            child: const SizedBox.expand(),
          ),
        );
    Widget layer(EndRead read, List<Widget> nodes) =>
        Positioned.fill(child: read.part(Stack(children: nodes)));
    final centre = plan.middle
        .map((card) => card.box)
        .reduce((a, b) => a.expandToInclude(b));
    return IgnorePointer(
      child: Stack(
        children: [
          layer(EndRead.banner, [
            says(laid.banner.box, '${result.sayings.first}', header: true),
          ]),
          if ((own, result.viewer) case (final own?, final viewer?))
            layer(EndRead.own, [says(plan.names[viewer].paper, own)]),
          layer(EndRead.board, [
            for (final (i, s) in result.seats.indexed)
              says(
                plan.cards[i].box.expandToInclude(plan.names[i].paper),
                spokenBold(result, i, marks),
                order: s.seat.seat.toDouble(),
              ),
            if (spokenNoOne(result) case final votes?)
              says(centre, votes, order: double.maxFinite),
          ]),
          layer(EndRead.foot, [says(centre, spokenCentre(result))]),
        ],
      ),
    );
  }
}

/// The painted board before the results are here: the evening's cloth with
/// nothing on it, its lantern out while they cannot be fetched.
class BoldEndWaiting extends StatelessWidget {
  const BoldEndWaiting({super.key, required this.failing});

  final bool failing;

  @override
  Widget build(BuildContext context) => BoardStage(
    hour: BoardHour.sunset,
    lampOut: failing,
    child: LayoutBuilder(
      builder: (context, room) => Stack(
        children: [
          BoardComing(
            places: BoardPlaces(
              size: room.biggest,
              friends: 1,
              textScale: MediaQuery.textScalerOf(context).scale(1),
              inset: MediaQuery.paddingOf(context).top,
            ),
            failing: failing,
            onRetry: null,
          ),
        ],
      ),
    ),
  );
}
