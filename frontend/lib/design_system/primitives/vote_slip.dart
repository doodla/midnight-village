import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../copy/copy.dart';
import '../feel/press.dart';
import '../layout/space.dart';
import '../skin/art_set.dart';
import '../skin/dress.dart';
import '../skin/dress_style.dart';
import '../skin/skin.dart';
import 'fit_line.dart';
import 'name_tag.dart';
import 'paper_mark.dart' show WaitingMark;
import 'paper_piece.dart';
import 'paper_seal.dart';
import 'player_row.dart';
import 'player_token.dart';
import 'vote_stamp.dart';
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
/// - [picked]: slid out a little over a sheet of amber, the paper of the
///   button under the board that still asks to give it. No mark: a tick here
///   read as a vote given.
/// - [stamped]: the vote is put on this row: a [PaperSeal] is pressed on the
///   sigil's lower corner. On bone it is given and on its way.
/// - [sealed]: the server has it (the owner's red row and seal, 22 November
///   2026): dried-blood red with bone words runs from the seal over the slip
///   ([VoteStamp]). The one red here that is not the Werewolf team's.
/// - [dimmed]: lies down into the felt (the paper solid, its shadow gone)
///   and its sigil and name dim alike.
/// - [practice]: "Practice" after the name, on its line.
/// - [state]: a player still to vote has the hourglass ([WaitingMark]) at the
///   row's end, one who left the game "Left"; one who has voted, nothing. The
///   room for either is kept in every row ([signRoomOf]), so no name moves
///   when one votes; No one and a practice player, whom the server plays, are
///   never waited for and have none.
///
/// [VoteSlip.noOne] is the board's last row, a choice like any other: the same
/// paper and ink, "No one", and a coiled rope on the sigil's dark disc
/// ([PlayerToken.noOne]). It never has an hourglass.
class VoteSlip extends StatefulWidget {
  const VoteSlip({
    super.key,
    required this.token,
    required this.name,
    this.size = PlayerRowSize.compact,
    this.stretch = 0,
    this.picked = false,
    this.sealed = false,
    bool? stamped,
    this.dimmed = false,
    this.practice = false,
    this.state = TagState.plain,
    this.onTap,
  }) : noOne = false,
       detail = null,
       stamped = stamped ?? sealed;

  const VoteSlip.noOne({
    super.key,
    this.size = PlayerRowSize.compact,
    this.stretch = 0,
    this.picked = false,
    this.sealed = false,
    bool? stamped,
    this.dimmed = false,
    this.detail,
    this.onTap,
  }) : token = null,
       name = VoteCopy.noOne,
       practice = false,
       state = TagState.plain,
       noOne = true,
       stamped = stamped ?? sealed;

  final TokenId? token;
  final String name;
  final PlayerRowSize size;

  /// How much taller than [size] the slip stands, where the room allows it.
  final double stretch;
  final bool picked;
  final bool sealed;

  /// The seal is on this row; where not said, wherever it is [sealed].
  final bool stamped;
  final bool dimmed;
  final bool practice;
  final TagState state;
  final bool noOne;

  /// A line under "No one": what a vote for it does.
  final String? detail;
  final VoidCallback? onTap;

  /// The amber sheet under a picked slip.
  static const under = ValueKey('under');

  /// The seal's width as a share of the sigil's ([PlayerRow]'s).
  static const sealShare = 0.6;

  /// The hourglass's width as a share of the sigil's, and its least.
  static const _signShare = 0.6;
  static const _signLeast = 24.0;

  static double _signOf(PlayerRowSize size) =>
      math.max(_signLeast, size.token.size * _signShare);

  static TextStyle detailStyle(BuildContext context) =>
      context.skin.typography.caption;

  static TextStyle _leftStyle(BuildContext context) =>
      context.skin.typography.tag;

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

  @override
  State<VoteSlip> createState() => _VoteSlipState();
}

class _VoteSlipState extends State<VoteSlip> with TickerProviderStateMixin {
  late final _stamp = VoteStamp(
    vsync: this,
    stamped: widget.stamped,
    given: widget.sealed,
    onChanged: () => setState(() {}),
  );

  @override
  void initState() {
    super.initState();
    // Made as it opens, so a slip that opens given plays no stamp.
    _stamp;
  }

  @override
  void didUpdateWidget(VoteSlip old) {
    super.didUpdateWidget(old);
    if (old.stamped == widget.stamped && old.sealed == widget.sealed) return;
    _stamp.follow(
      stamped: widget.stamped,
      given: widget.sealed,
      still: Motion.within(context, Motion.quick) == Duration.zero,
    );
  }

  @override
  void dispose() {
    _stamp.dispose();
    super.dispose();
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

  /// Your vote is on this row, as it is drawn: a change on its way has taken
  /// it off.
  bool get _yours => widget.sealed && widget.stamped;

  /// What is said after the name: your vote is on it, and where its player
  /// is.
  String? get _spoken {
    final said = [
      ?widget.detail,
      if (_yours) SpokenCopy.yourVote,
      if (widget.state == TagState.pending) SpokenCopy.stillToGo,
      if (widget.state == TagState.gone) CommonCopy.left,
    ];
    return said.isEmpty ? null : said.join(', ');
  }

  /// The seal's middle on a slip laid out as [slip]: where the red starts.
  Offset _sealMiddle(Size slip) {
    final sigil = widget.size.token.size;
    final seal = sigil * VoteSlip.sealShare;
    final inset = seal * (PaperSeal.tiltReach + 0.5);
    return Offset(
      Space.sm + sigil - inset,
      (slip.height + sigil) / 2 - inset - PaperSeal.drop,
    );
  }

  /// The slip's paper with all that is on it, whole in each of its two
  /// colours: the red is cut over the bone, never blended from it (a grey
  /// between them that neither ink reads on).
  Widget _paper(
    BuildContext context,
    Animation<double> press, {
    required bool red,
  }) {
    final w = widget;
    final skin = context.skin;
    final ground = context.ground;
    const part = PaperPart.scrap;
    final ink = red ? ground.onDanger : PaperPiece.inkOf(context, part);
    final style = w.size.nameStyle(skin.typography).copyWith(color: ink);
    final tokenSize = w.size.token.size;
    final seal = tokenSize * VoteSlip.sealShare;
    final sigil = Stack(
      clipBehavior: Clip.none,
      children: [
        if (w.noOne)
          PlayerToken.noOne(size: w.size.token)
        else
          PlayerToken(w.token, size: w.size.token, ringColor: ink),
        // Stamped inside the sigil's lower right corner, so it never hangs
        // below the paper or reaches the name.
        // One seal: on the red as soon as there is any.
        if (_stamp.hasSeal && red == _stamp.hasRed)
          Positioned(
            right: seal * PaperSeal.tiltReach,
            bottom: seal * PaperSeal.tiltReach + PaperSeal.drop,
            child: PaperSeal(size: seal, landing: _stamp.seal),
          ),
      ],
    );
    final Widget name = switch (w.detail) {
      null => FitWords(w.name, maxLines: 2, style: style),
      final detail => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FitWords(w.name, maxLines: 1, style: style),
          Text(
            detail,
            style: VoteSlip.detailStyle(context).copyWith(color: ink),
          ),
        ],
      ),
    };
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
    return PaperPiece(
      part: part,
      id: (w.token, w.name),
      // Once locked, the others lie down into the felt: solid paper, never
      // a see-through ghost of it.
      pressed: w.dimmed,
      press: AnimationMax(press, _stamp.dip),
      lifted: w.picked,
      fill: red ? ground.danger : null,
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
  }

  /// How far a picked slip slides out, to the side alone: it stays clear of
  /// the board's wood and of the row above.
  static const _outBy = Space.sm;

  /// The slip, drawn out over the amber sheet that was under it while it is
  /// picked and the server has no vote on it.
  Widget _out(BuildContext context, Widget slip) {
    final out = widget.picked && !widget.sealed;
    return TweenAnimationBuilder<double>(
      tween: Tween(end: out ? _outBy : 0),
      duration: Motion.within(context, Motion.quick),
      curve: Motion.curve,
      builder: (context, dx, slip) => Stack(
        fit: StackFit.passthrough,
        clipBehavior: Clip.none,
        children: [
          // There until the slip lies over all of it again.
          if (dx > 0)
            Positioned.fill(
              child: ExcludeSemantics(
                child: PaperPiece(
                  key: VoteSlip.under,
                  part: PaperPart.scrap,
                  id: (widget.name, 'under'),
                  fill: context.ground.accent,
                  child: const SizedBox.expand(),
                ),
              ),
            ),
          Transform.translate(offset: Offset(dx, 0), child: slip),
        ],
      ),
      child: slip,
    );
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
    Widget shown(Animation<double> press) => Stack(
      fit: StackFit.passthrough,
      clipBehavior: Clip.none,
      children: [
        if (!_stamp.allRed) _paper(context, press, red: false),
        if (_stamp.hasRed)
          ClipPath(
            key: const ValueKey(VoteStamp),
            clipper: RedReach(
              run: _stamp.red,
              seal: _stamp.seal,
              from: _sealMiddle,
              round: w.size.token.size * VoteSlip.sealShare * 0.7,
            ),
            clipBehavior: _stamp.allRed ? Clip.none : Clip.antiAlias,
            child: _paper(context, press, red: true),
          ),
      ],
    );
    return Semantics(
      label: w.name,
      value: _spoken,
      button: _tappable ? true : null,
      selected: _tappable || _yours ? w.picked || _yours : null,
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
          child: _out(context, shown(press)),
        ),
      ),
    );
  }
}
