import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../copy/copy.dart';
import '../feel/press.dart';
import '../layout/space.dart';
import '../skin/art_set.dart';
import '../skin/dress.dart';
import '../skin/dress_style.dart';
import '../skin/skin.dart';
import 'coiled_rope.dart';
import 'fit_line.dart';
import 'name_tag.dart';
import 'paper_mark.dart';
import 'paper_piece.dart';
import 'paper_seal.dart';
import 'player_row.dart';
import 'player_token.dart';
import 'you_tag.dart';

/// A player on the vote's board (09): a slip of bone paper laid on the felt
/// (a [PaperPiece] of part scrap: one soft shadow, from the screen's one
/// light; no pin), their sigil as a cut disc and their name in the name face,
/// wrapped between words and set smaller before it is ever cut. It is laid
/// out exactly as a [PlayerRow] of the same [size] (the vote measures its
/// rows by that), and plain it IS that row.
///
/// - [onTap]: it is a button; a finger sinks the paper into its shadow the
///   frame it lands ([Pressable], by paint alone).
/// - [picked]: lifted, with the paper mark on its corner (in a picked tag's
///   navy wax, so it stands off the bone): chosen, not yet final (the amber
///   plaque under the board still asks to give it).
/// - [sealed]: the vote given to this row (the owner's red row and seal,
///   22 November 2026): the slip is cut in dried-blood red with bone words,
///   and a [PaperSeal] lands on the sigil's lower corner (in place at once on
///   a slip that opened sealed). The one red here that is not the Werewolf
///   team's, and only on a given vote.
/// - [dimmed]: lies down into the felt (the paper solid, its shadow gone)
///   and its sigil and name dim alike.
/// - [practice]: "Practice" after the name, on its line.
/// - [state]: a player still to vote has the hourglass ([WaitingMark]) at the
///   row's end, one who left the game "Left"; one who has voted, nothing. The
///   room for either is kept in every row ([signRoomOf]), so no name moves
///   when one votes; No one and a practice player, whom the server plays, are
///   never waited for and have none.
///
/// [VoteSlip.noOne] is the board's last row: night-blue paper with bone
/// words, "No one", and a [CoiledRope] where the sigil sits.
class VoteSlip extends StatefulWidget {
  const VoteSlip({
    super.key,
    required this.token,
    required this.name,
    this.size = PlayerRowSize.compact,
    this.stretch = 0,
    this.picked = false,
    this.sealed = false,
    this.dimmed = false,
    this.practice = false,
    this.state = TagState.plain,
    this.onTap,
  }) : noOne = false;

  const VoteSlip.noOne({
    super.key,
    this.size = PlayerRowSize.compact,
    this.stretch = 0,
    this.picked = false,
    this.sealed = false,
    this.dimmed = false,
    this.onTap,
  }) : token = null,
       name = VoteCopy.noOne,
       practice = false,
       state = TagState.plain,
       noOne = true;

  final TokenId? token;
  final String name;
  final PlayerRowSize size;

  /// How much taller than [size] the slip stands, where the room allows it.
  final double stretch;
  final bool picked;
  final bool sealed;
  final bool dimmed;
  final bool practice;
  final TagState state;
  final bool noOne;
  final VoidCallback? onTap;

  /// The seal's width as a share of the sigil's ([PlayerRow]'s).
  static const sealShare = 0.6;

  /// The hourglass's width as a share of the sigil's, and its least.
  static const _signShare = 0.6;
  static const _signLeast = 24.0;

  static double _signOf(PlayerRowSize size) =>
      math.max(_signLeast, size.token.size * _signShare);

  static TextStyle _leftStyle(BuildContext context) =>
      context.skin.typography.bodyStrong;

  /// The room kept at a row's end for the hourglass or "Left", with the gap
  /// before it.
  static double signRoomOf(
    BuildContext context,
    PlayerRowSize size, {
    bool practice = false,
  }) {
    if (practice) return 0;
    final left = TextPainter(
      text: TextSpan(text: CommonCopy.left, style: _leftStyle(context)),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final width = left.width.ceilToDouble();
    left.dispose();
    return size.gap + math.max(width, _signOf(size));
  }

  /// How far No one's night-blue is lit from the board's panel toward the
  /// moon, so the slip stands off the board it lies on.
  static const noOneLight = 0.15;

  @override
  State<VoteSlip> createState() => _VoteSlipState();
}

class _VoteSlipState extends State<VoteSlip> {
  /// The slip opened already sealed: no stamp to play (read as it opens,
  /// not when the seal is first drawn).
  late final bool _openedSealed;

  @override
  void initState() {
    super.initState();
    _openedSealed = widget.sealed;
  }

  bool get _tappable => widget.onTap != null && !widget.dimmed;

  /// The row's end: the hourglass, fading out as the vote is given, or
  /// "Left".
  Widget _sign(BuildContext context, Color ink) {
    final size = widget.size;
    return SizedBox(
      width: VoteSlip.signRoomOf(context, size) - size.gap,
      child: Align(
        alignment: Alignment.centerRight,
        child: switch (widget.state) {
          TagState.plain => null,
          TagState.gone => Text(
            CommonCopy.left,
            maxLines: 1,
            softWrap: false,
            style: VoteSlip._leftStyle(context).copyWith(color: ink),
          ),
          TagState.pending || TagState.done => AnimatedOpacity(
            opacity: widget.state == TagState.pending ? 1 : 0,
            duration: Motion.within(context, Motion.settle),
            curve: Motion.curve,
            child: WaitingMark(size: VoteSlip._signOf(size)),
          ),
        },
      ),
    );
  }

  /// What is said after the name: your vote is on it, and where its player
  /// is.
  String? get _spoken {
    final said = [
      if (widget.sealed) SpokenCopy.yourVote,
      if (widget.state == TagState.pending) SpokenCopy.stillToGo,
      if (widget.state == TagState.gone) CommonCopy.left,
    ];
    return said.isEmpty ? null : said.join(', ');
  }

  @override
  Widget build(BuildContext context) {
    final w = widget;
    if (!context.dress.isPaper) {
      return PlayerRow(
        token: w.token,
        name: w.name,
        size: w.size,
        stretch: w.stretch,
        picked: w.picked,
        sealed: w.sealed,
        dimmed: w.dimmed,
        practice: w.practice,
        onTap: w.onTap,
      );
    }
    final skin = context.skin;
    final ground = context.ground;
    const part = PaperPart.scrap;
    final night = w.noOne && !w.sealed;
    final ink = w.sealed
        ? ground.onDanger
        : night
        ? skin.night.text
        : PaperPiece.inkOf(context, part);
    final style = w.size.nameStyle(skin.typography).copyWith(color: ink);
    final tokenSize = w.size.token.size;
    final seal = tokenSize * VoteSlip.sealShare;
    final sigil = Stack(
      clipBehavior: Clip.none,
      children: [
        if (w.noOne)
          CoiledRope(size: tokenSize)
        else
          PlayerToken(w.token, size: w.size.token, ringColor: ink),
        // Stamped inside the sigil's lower right corner, so it never hangs
        // below the paper or reaches the name.
        if (w.sealed)
          Positioned(
            right: seal * PaperSeal.tiltReach,
            bottom: seal * PaperSeal.tiltReach + PaperSeal.drop,
            child: PaperSeal(size: seal, lands: !_openedSealed),
          ),
      ],
    );
    final name = FitWords(w.name, maxLines: 2, style: style);
    final content = Padding(
      padding: EdgeInsets.fromLTRB(
        Space.sm,
        Space.xxs,
        w.size.endPadding,
        Space.xxs,
      ),
      child: Row(
        spacing: w.size.gap,
        children: [
          sigil,
          Expanded(
            child: w.practice
                ? Row(
                    spacing: Space.sm,
                    children: [
                      Flexible(child: name),
                      PracticeTag(ink: ink),
                    ],
                  )
                : Align(alignment: Alignment.centerLeft, child: name),
          ),
          if (!w.noOne && !w.practice) _sign(context, ink),
        ],
      ),
    );
    Widget paper(Animation<double> press) => PaperPiece(
      // The red is cut in on the frame of the lock, never blended from bone
      // (a grey between them that neither ink reads on).
      key: ValueKey(w.sealed),
      part: part,
      id: (w.token, w.name),
      // Once locked, the others lie down into the felt: solid paper, never
      // a see-through ghost of it.
      pressed: w.dimmed,
      press: press,
      lifted: w.picked,
      fill: w.sealed
          ? ground.danger
          : night
          ? Color.lerp(
              skin.night.panel,
              skin.night.quietText,
              VoteSlip.noOneLight,
            )
          : null,
      duration: Motion.within(context, Motion.quick),
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: w.size.height + w.stretch),
        child: AnimatedOpacity(
          duration: Motion.within(context, Motion.quick),
          opacity: w.dimmed ? skin.dimmed : 1,
          child: content,
        ),
      ),
    );
    // The navy wax of a picked tag, so the mark stands off the bone.
    Widget shown(Animation<double> press) => PaperMarkCorner(
      shown: w.picked && !w.sealed,
      seal: true,
      child: paper(press),
    );
    return Semantics(
      label: w.name,
      value: _spoken,
      button: _tappable ? true : null,
      selected: _tappable || w.sealed ? w.picked || w.sealed : null,
      enabled: w.dimmed ? false : null,
      excludeSemantics: true,
      onTap: _tappable ? w.onTap : null,
      // The press answers the frame the finger lands.
      child: Pressable(
        enabled: _tappable,
        builder: (context, press, _) => GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTap: _tappable ? w.onTap : null,
          child: shown(press),
        ),
      ),
    );
  }
}
