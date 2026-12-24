import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../../../design_system/copy/copy.dart';
import '../../../../../design_system/layout/space.dart';
import '../../../../../design_system/models/role.dart';
import '../../../../../design_system/primitives/clock_banner.dart';
import '../../../../../design_system/skin/skin.dart';
import '../../../../../design_system/skin/werewolf_portrait.dart';
import '../../../../../design_system/standin/standin_art.dart';
import '../../../../../design_system/standin/standin_layout.dart';
import '../../../../../design_system/standin/standin_paint.dart';
import '../talk_square.dart';

/// The title and the time, each on its own slip over the sky.
class StandinHead extends StatefulWidget {
  const StandinHead({
    super.key,
    required this.layout,
    required this.title,
    required this.clock,
  });

  final StandinLayout layout;
  final String title;
  final Countdown? clock;

  @override
  State<StandinHead> createState() => _StandinHeadState();
}

class _StandinHeadState extends State<StandinHead> {
  SlipWords? _title;
  TornPaper? _paper;
  StandinLayout? _for;

  TextStyle _style(BuildContext context) => widget.layout
      .titleStyle(context.skin)
      .copyWith(color: context.skin.paper.text);

  void _cut(BuildContext context) {
    if (_for == widget.layout) return;
    _for = widget.layout;
    _title?.dispose();
    final style = _style(context);
    final small = widget.layout.small;
    final title = _title = SlipWords(
      widget.title,
      style,
      padding: EdgeInsets.fromLTRB(
        Space.lg,
        small ? Space.xs : Space.sm,
        Space.lg,
        small ? Space.sm : Space.md,
      ),
    );
    _paper = TornPaper(
      Size(ClockBanner.slotWidth(style) + Space.xl, title.size.height),
      1,
    );
  }

  @override
  void dispose() {
    _title?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _cut(context);
    final layout = widget.layout;
    final paper = context.skin.paper.ground;
    final top = layout.headTop + MediaQuery.paddingOf(context).top;
    return RepaintBoundary(
      child: Stack(
        children: [
          Positioned(
            left: layout.headSide,
            top: top,
            child: Semantics(
              header: true,
              label: widget.title,
              child: CustomPaint(
                size: _title!.size,
                painter: SlipPaint(words: _title, paper: paper),
              ),
            ),
          ),
          if (widget.clock != null)
            Positioned(
              right: layout.headSide,
              top: top,
              width: _paper!.size.width,
              height: _paper!.size.height,
              child: CustomPaint(
                painter: SlipPaint(torn: _paper, paper: paper),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: Space.sm),
                  // Its own layer: a second passing paints the digits alone.
                  child: RepaintBoundary(
                    child: ClockNumber(
                      countdown: widget.clock,
                      style: _style(context),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The talk's own middle: the deck's role cards, drawn as one picture.
class TalkCards extends StatefulWidget {
  const TalkCards({super.key, required this.layout, required this.pictures});

  final StandinLayout layout;
  final StandinPictures pictures;

  @override
  State<TalkCards> createState() => _TalkCardsState();
}

class _TalkCardsState extends State<TalkCards> {
  var _cards = const <CardFace>[];
  StandinLayout? _for;

  void _lay(BuildContext context) {
    if (_for == widget.layout) return;
    _for = widget.layout;
    _drop();
    final skin = context.skin;
    _cards = [
      for (final (i, pile) in widget.layout.piles.indexed)
        (
          art: context.roleArt(pile.role),
          box: widget.layout.cards[i],
          red: pile.role.team == TeamId.werewolf,
          words: TextPainter(
            text: TextSpan(
              text: pile.label,
              style: skin.typography.tag.copyWith(
                color: pile.role.team == TeamId.werewolf
                    ? skin.paper.onDanger
                    : skin.paper.text,
              ),
            ),
            textDirection: TextDirection.ltr,
          )..layout(),
        ),
    ];
  }

  void _drop() {
    for (final card in _cards) {
      card.words.dispose();
    }
  }

  @override
  void dispose() {
    _drop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _lay(context);
    final skin = context.skin;
    return RepaintBoundary(
      child: CustomPaint(
        size: Size.infinite,
        painter: CardsPaint(
          widget.pictures,
          _cards,
          paper: skin.paper.ground,
          red: skin.paper.danger,
        ),
        child: Stack(
          children: [
            for (final (i, pile) in widget.layout.piles.indexed)
              Positioned.fromRect(
                rect: widget.layout.cards[i],
                child: Semantics(
                  button: true,
                  label: pile.label,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () =>
                        unawaited(SquareBoard.openRole(context, pile.role)),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// "My night" as a slip of paper with this phone's own sign on it.
class NightNote extends StatefulWidget {
  const NightNote({
    super.key,
    required this.layout,
    required this.pictures,
    required this.own,
  });

  final StandinLayout layout;
  final StandinPictures pictures;
  final int? own;

  @override
  State<NightNote> createState() => _NightNoteState();
}

class _NightNoteState extends State<NightNote> {
  late final SlipWords _words;
  var _made = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_made) return;
    _made = true;
    final layout = widget.layout;
    final style = context.skin.typography.buttonLabel.copyWith(
      color: context.skin.paper.text,
    );
    final spare = (layout.note - style.fontSize! * style.height!) / 2;
    _words = SlipWords(
      TalkCopy.myNight,
      style,
      padding: EdgeInsets.fromLTRB(layout.note, spare, Space.lg, spare),
    );
  }

  @override
  void dispose() {
    _words.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: _words.size,
    painter: NotePaint(
      widget.pictures,
      _words,
      own: widget.own,
      paper: context.skin.paper.ground,
    ),
  );
}

/// The vote's own middle: the coil, "No one" on it and this phone's own sign.
class VoteCoil extends StatefulWidget {
  const VoteCoil({
    super.key,
    required this.layout,
    required this.pictures,
    required this.own,
    required this.out,
    required this.picked,
    required this.given,
    required this.givenNoOne,
    required this.onNoOne,
  });

  final StandinLayout layout;
  final StandinPictures pictures;
  final int? own;
  final bool out;
  final bool picked;
  final bool given;
  final bool givenNoOne;
  final VoidCallback? onNoOne;

  @override
  State<VoteCoil> createState() => _VoteCoilState();
}

class _VoteCoilState extends State<VoteCoil> {
  SlipWords? _noOne;
  (StandinLayout, bool)? _for;

  @override
  void dispose() {
    _noOne?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final layout = widget.layout;
    if (_for != (layout, widget.givenNoOne)) {
      _for = (layout, widget.givenNoOne);
      _noOne?.dispose();
      _noOne = SlipWords(
        VoteCopy.noOne,
        layout
            .nameStyle(skin)
            .copyWith(
              color: widget.givenNoOne ? skin.paper.onDanger : skin.paper.text,
            ),
        lean: -1.5,
      );
    }
    final at = Offset(
      layout.middle,
      layout.hank.top +
          layout.hank.height * StandinArt.noOneDown +
          _noOne!.size.height / 2,
    );
    return RepaintBoundary(
      child: CustomPaint(
        size: Size.infinite,
        painter: CoilPaint(
          pictures: widget.pictures,
          layout: layout,
          noOne: _noOne!,
          noOneAt: at,
          paper: widget.givenNoOne ? skin.paper.danger : skin.paper.ground,
          edge: widget.picked ? skin.night.accent : null,
          out: widget.out,
          own: widget.own,
          ring: skin.night.accent,
          given: widget.given,
        ),
        child: Stack(
          children: [
            Positioned.fromRect(
              rect: layout.hank.expandToInclude(
                Rect.fromCenter(
                  center: at,
                  width: _noOne!.size.width,
                  height: _noOne!.size.height,
                ),
              ),
              child: Semantics(
                button: true,
                selected: widget.picked,
                label: VoteCopy.noOne,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: widget.onNoOne,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
