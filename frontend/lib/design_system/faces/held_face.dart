import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';

import '../layout/space.dart';
import '../models/role.dart';
import '../primitives/art_picture.dart';
import '../primitives/balanced_text.dart';
import '../primitives/fit_line.dart';
import '../primitives/face_down_card.dart';
import '../primitives/paper_card.dart';
import '../primitives/screen_lantern.dart';
import '../skin/dress.dart';
import '../skin/ground.dart';
import '../skin/ground_scope.dart';
import '../skin/card_back_scope.dart';
import '../skin/art_set.dart';
import '../skin/skin.dart';
import '../skin/werewolf_portrait.dart';
import 'face_content.dart';
import 'role_steps_card.dart';
import 'role_steps_plan.dart';
import 'spoken_pieces.dart';

part 'held_face_layout.dart';

/// Every secret, drawn as the card it is (S04) on one piece of paper.
///
/// A page with [FacePage.steps] is a role's whole card as picture steps
/// (`RoleStepsCard`: 04, "You" at night): the same height whatever the role,
/// so a neighbour learns nothing from it ([stepsShape]). Every other page has
/// the portrait large across its top, a name and the page's lines under it in
/// the mock's body type. A face of several pages (My night, "You" after a result) shows them
/// all at once, stacked: the first page as above, each other page under it
/// as a row, a small portrait beside its words, so nothing waits behind a
/// gesture nobody finds (cold read on the real screens: two dots and no way
/// to the second page). One design for 04's card, "You" on the night board
/// and 08's My night.
///
/// - [fill]: the face takes the whole box it is given (04: the card turns
///   over in place, in the face-down card's own frame, which takes the whole
///   height between the screen's title and its foot); the words take what
///   they need and the portrait the rest, its art whole in 3 by 4 as large
///   as that allows, at most the card's inner width, centred.
/// - Otherwise (a face drawn over the screen): as wide as it is given (most
///   of the screen: [widthFor]) and as tall as its words and a portrait of
///   its natural shape need, at most the height it is given; the portrait
///   gives up what the height lacks. Never an empty lower half.
///
/// Its text is set at most [maxTextScale] times larger. When the words leave
/// the portrait less than [minPortraitShare] of the card's width, they step
/// down to a compact type still at the reading floor (the name as a heading,
/// the lines at 16); only when even that leaves too little is the whole card
/// set smaller. The portrait is never a strip, and a role's art is never
/// cropped: it is shown whole in a window of its own shape, the paper beside
/// it. Lines are balanced, so no paragraph
/// ends on one word alone.
///
/// Hidden information: the words are left out of what a screen reader reads
/// unless the player asked for them ([announce], the explicit activation).
/// The portrait is always decoded at [portraitBox] (precached at start), so a
/// reveal fetches nothing.
class HeldFace extends StatelessWidget {
  const HeldFace({
    super.key,
    required this.content,
    required this.page,
    this.announce = false,
    this.fill = false,
    this.slide,
    this.larger = 1,
    this.bare = false,
  });

  final FaceContent content;

  /// Which page is first: kept for the hold count; a face of several pages
  /// always shows them all, the first one large.
  final int page;

  /// Read the page aloud (the player activated the face with a screen
  /// reader, a switch or the keyboard).
  final bool announce;

  /// Fill the box given (04, in place) rather than follow the words.
  final bool fill;

  /// Slides a role's card that is taller than its room.
  final ScrollController? slide;

  /// Its words are this much larger than the phone's text size.
  final double larger;

  /// Without its paper: the screen has laid [sheet] under it.
  final bool bare;

  /// The widest a face drawn over the screen gets (a tablet).
  static const maxWidth = 420.0;

  /// A portrait's natural shape, height over width (S04: 318 over 286).
  static const portraitShape = 1.1;

  /// The least of the card's width the portrait keeps (its height): the
  /// whole art (never cropped) still large enough to tell. The words step
  /// down first, then the whole card is set smaller.
  static const minPortraitShare = 0.46;

  /// The same with other pages stacked under the first: the first page's
  /// portrait gives up more, so the pages stay at the reading floor.
  static const minStackedPortraitShare = 0.35;

  /// The height, over the width, of a role's card drawn over a screen that has
  /// the room: every role's words at their size, and as much more as larger
  /// text asks for.
  static const stepsShape = 1.55;

  /// Faces cap their own text scale.
  static const maxTextScale = 1.6;

  /// The height at which every role's words are at the reading floor beside
  /// the least portrait, on the narrowest phone.
  static const _readable = 440.0;

  /// The least height a [fill]ed face should have to be read at this phone's
  /// text size: a fixed one, whatever the role.
  static double readable(BuildContext context) =>
      _readable *
      MediaQuery.textScalerOf(context).scale(1).clamp(1, maxTextScale);

  /// A role's card over the night board is this tall, of the screen: about as
  /// far down as a finger on "You" leaves clear on a tall phone.
  static const _overBoard = 0.56;

  /// The foot of a role's card over the night board from [top] down, not past
  /// [bottom]; null for any other [content]. The phone alone sets its height:
  /// the same for every role, wherever the finger is, and never too low to
  /// read, so on a short phone it lies under the finger.
  static double? footOver(
    BuildContext context,
    FaceContent content, {
    required double top,
    required double bottom,
  }) {
    if (content.pages.first.steps == null) return null;
    final tall = MediaQuery.sizeOf(context).height * _overBoard;
    return math.min(bottom, top + math.max(_readable, tall));
  }

  /// The paper around the card's content (S04: 12, 12 and 20 below).
  static const padding = EdgeInsets.fromLTRB(
    Space.md,
    Space.md,
    Space.md,
    Space.lgPlus,
  );

  /// The same sheet while an in-place face turns back to its cover.
  /// Its size comes from the turn. Nothing here knows the role.
  static const barePaper = IgnorePointer(
    child: ExcludeSemantics(
      child: GroundScope(
        ground: GroundKind.night,
        child: PaperCard(
          lift: PaperLift.heroSlab,
          padding: padding,
          child: SizedBox.expand(),
        ),
      ),
    ),
  );

  /// The height, over the width, a face that opened by itself under a clock
  /// is given where the screen has it: its words at their size and its art.
  static const openShape = 1.3;

  /// Between the portrait, the name and the lines (S04: 12).
  static const gap = Space.md;

  /// A face drawn over a screen [screenWidth] wide: the gutters left out.
  static double widthFor(double screenWidth) =>
      math.min(maxWidth, screenWidth - 2 * Space.gutter);

  /// The least room between the phone's top inset and the paper over a
  /// screen: a role's card leads with words, so it stays under the screen's
  /// lantern as a banner's title does ([ScreenLantern.wordsTop]).
  static double topRoom(BuildContext context, FaceContent content) {
    final steps = content.pages.first.steps;
    if (steps == null) return Space.sm;
    final words = ScreenLantern.wordsTop(
      steps.over ?? steps.role.displayName,
      context.skin.typography.display,
      MediaQuery.textScalerOf(context).clamp(maxScaleFactor: maxTextScale),
    );
    return math.max(Space.sm, words - padding.top);
  }

  /// The height a role's card has inside a face [width] wide with [room] for
  /// it: all of it where it [fill]s its box.
  static double _stepsTall(
    BuildContext context,
    double width,
    double room, {
    required bool fill,
  }) => fill && room.isFinite
      ? room
      : math.min(
          room,
          width * stepsShape * MediaQuery.textScalerOf(context).scale(1),
        );

  /// Works out where everything on [content]'s role card goes in a face of
  /// this size, before a finger asks for it: showing it then only looks it up.
  static void warm(
    BuildContext context,
    FaceContent content,
    Size size, {
    required bool fill,
    double larger = 1,
  }) {
    final steps = content.pages.first.steps;
    if (steps == null || size.width <= padding.horizontal) return;
    final scaler = _scaler(context, larger);
    final width = size.width - padding.horizontal;
    final room = math.max(0.0, size.height - padding.vertical);
    RoleStepsPlan.of(
      context,
      steps,
      Size(
        width,
        fill ? room : math.min(room, width * stepsShape * scaler.scale(1)),
      ),
      scaler: scaler,
    );
  }

  /// The box every face's portrait is decoded for (the largest it is drawn).
  static Size get portraitBox {
    final width = maxWidth - padding.horizontal;
    return Size(width, width * portraitShape);
  }

  Widget _paper(Widget content) => bare
      ? GroundScope(
          ground: GroundKind.paper,
          child: Padding(padding: padding, child: content),
        )
      : PaperCard(lift: PaperLift.heroSlab, padding: padding, child: content);

  /// The face's paper with nothing on it, as large as its box.
  static Widget sheet() => const GroundScope(
    ground: GroundKind.night,
    child: PaperCard(
      lift: PaperLift.heroSlab,
      padding: EdgeInsets.zero,
      child: SizedBox.expand(),
    ),
  );

  /// The pictures on [content]'s first page, each with the box it is decoded
  /// for there.
  static List<(ArtImage, Size)> pictures(
    BuildContext context,
    FaceContent content,
  ) {
    final page = content.pages.first;
    return [
      if (page.portrait is MoonFacePortrait)
        (context.skin.art.sleepingVillage, portraitBox),
      for (final role in page.steps?.shows ?? const <RoleId?>{})
        if (role == null)
          (context.cardBack, FaceDownSize.board.mock)
        else
          (context.roleArt(role), portraitBox),
      if (page.portrait case RoleFacePortrait(
        :final role,
      ) when page.steps == null)
        (context.roleArt(role), portraitBox),
    ];
  }

  static TextScaler _scaler(BuildContext context, double larger) {
    final own = MediaQuery.textScalerOf(
      context,
    ).clamp(maxScaleFactor: maxTextScale);
    return larger == 1 ? own : TextScaler.linear(own.scale(1) * larger);
  }

  @override
  Widget build(BuildContext context) {
    final shown = content.pages.first;
    final more = content.pages.skip(1).toList();
    final card = GroundScope(
      ground: GroundKind.night,
      child: MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: _scaler(context, larger)),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.hasBoundedWidth
                ? constraints.maxWidth
                : widthFor(MediaQuery.sizeOf(context).width);
            return SizedBox(
              width: width,
              height: fill && constraints.hasBoundedHeight
                  ? constraints.maxHeight
                  : null,
              child: _paper(
                _Content(
                  page: shown,
                  more: more,
                  height: constraints.maxHeight - padding.vertical,
                  fill: fill,
                  slide: slide,
                ),
              ),
            );
          },
        ),
      ),
    );
    if (!announce) return ExcludeSemantics(child: card);
    return Semantics(
      container: true,
      liveRegion: true,
      label: spokenInTurn([for (final p in content.pages) p.spoken]),
      child: ExcludeSemantics(child: card),
    );
  }
}

/// The portrait over the words, in [height] at most (infinite: no limit).
/// The words are in the mock's type; when that leaves the portrait less
/// than its least share, the next frame sets them in the compact type (one
/// set of words in the tree, never both), and when even that is too tall the
/// whole is set smaller.
class _Content extends StatefulWidget {
  const _Content({
    required this.page,
    required this.more,
    required this.height,
    required this.fill,
    required this.slide,
  });

  final FacePage page;

  /// The face's other pages, stacked under [page].
  final List<FacePage> more;
  final double height;
  final bool fill;
  final ScrollController? slide;

  @override
  State<_Content> createState() => _ContentState();
}

class _ContentState extends State<_Content> {
  /// The words are compact, for the room this was found in.
  Object? _compactFor;

  /// What the choice depends on: the page, the room, the text size.
  Object _room(double width) => (
    widget.page.spoken,
    widget.more.length,
    widget.height,
    widget.fill,
    width,
    MediaQuery.textScalerOf(context),
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final room = _room(constraints.maxWidth);
      final compact = _compactFor == room;
      final width = constraints.maxWidth;
      if (widget.page.steps case final steps?) {
        return RoleStepsCard(
          steps,
          height: HeldFace._stepsTall(
            context,
            width,
            widget.height,
            fill: widget.fill,
          ),
          slide: widget.slide,
        );
      }
      return FittedBox(
        fit: BoxFit.scaleDown,
        alignment: widget.fill ? Alignment.center : Alignment.topCenter,
        child: SizedBox(
          width: constraints.maxWidth,
          child: _PortraitOverWords(
            height: widget.height,
            fill: widget.fill,
            least:
                width *
                (widget.more.isEmpty
                    ? HeldFace.minPortraitShare
                    : HeldFace.minStackedPortraitShare),
            natural: width * HeldFace.portraitShape,
            gap: HeldFace.gap,
            onCramped: compact
                ? null
                : () => WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted) setState(() => _compactFor = room);
                  }),
            children: [
              _Portrait(widget.page.portrait),
              _Words(page: widget.page, more: widget.more, compact: compact),
            ],
          ),
        ),
      );
    },
  );
}

/// The page's name and lines, then the face's other pages as rows, in
/// the paper's ink: in the mock's type, or [compact] (a heading-size name,
/// 16 px lines, closer).
class _Words extends StatelessWidget {
  const _Words({required this.page, required this.more, required this.compact});

  final FacePage page;
  final List<FacePage> more;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final ink = context.ground.text;
    final type = skin.typography;
    final body = compact ? type.body : type.bodyLarge;
    return Padding(
      // S04: the description sits 8 in from the portrait's edges.
      padding: const EdgeInsets.symmetric(horizontal: Space.sm),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        spacing: compact ? Space.xs : Space.sm,
        children: [
          if (page.name case final name?)
            FitLine(
              name,
              style: (compact ? type.headline : type.heroRole).copyWith(
                color: ink,
              ),
            ),
          for (final line in page.lines)
            BalancedText(line, style: body.copyWith(color: ink)),
          for (final other in more) _PageRow(other),
        ],
      ),
    );
  }
}

/// Another page of the face, under the first: a hairline, then its small
/// portrait beside its name and lines (at the reading floor).
class _PageRow extends StatelessWidget {
  const _PageRow(this.page);

  final FacePage page;

  /// The small portrait's width.
  static const portrait = 56.0;

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final ground = context.ground;
    final type = skin.typography;
    return Container(
      padding: const EdgeInsets.only(top: Space.sm),
      // Dressed up the paper has no rule: the room above the words is it.
      decoration: context.dress.isPaper
          ? null
          : BoxDecoration(
              border: Border(
                top: BorderSide(color: ground.hairline, width: skin.shape.ring),
              ),
            ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: Space.md,
        children: [
          SizedBox(
            width: portrait,
            height: portrait * HeldFace.portraitShape,
            child: _Portrait(page.portrait),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              spacing: Space.xxs,
              children: [
                if (page.name case final name?)
                  FitLine(
                    name,
                    style: type.heading.copyWith(color: ground.text),
                  ),
                // Beside the small portrait: wraps between words, never
                // inside one ("Dealt: Doppelganger" at large text).
                for (final line in page.lines)
                  FitWords(line, style: type.body.copyWith(color: ground.text)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The face's portrait: a role, cut around its face; or the moon over the
/// sleeping village (a page that saw no card).
class _Portrait extends StatelessWidget {
  const _Portrait(this.portrait);

  final FacePortrait portrait;

  /// Where the sleeping village is cut for a portrait: its moon.
  static const moonFocus = Alignment(-0.55, -1);

  @override
  Widget build(BuildContext context) {
    final skin = context.skin;
    final radius = BorderRadius.circular(skin.shape.radiusTiny);
    final framed = Container(
      // Dressed up the portrait has no frame (its shadow is its edge).
      foregroundDecoration: context.dress.isPaper
          ? null
          : BoxDecoration(
              borderRadius: radius,
              border: Border.all(
                color: context.ground.hairline,
                width: skin.shape.ring,
              ),
            ),
      child: ClipRRect(
        borderRadius: radius,
        child: switch (portrait) {
          RoleFacePortrait(:final role) => ArtPicture(
            context.roleArt(role),
            decodeAt: HeldFace.portraitBox,
          ),
          MoonFacePortrait() => ArtPicture(
            skin.art.sleepingVillage,
            focus: moonFocus,
            decodeAt: HeldFace.portraitBox,
          ),
        },
      ),
    );
    // A role's art is never cropped (owner, 24 November 2026: "scale the
    // image so the whole thing sits and showed in the frame"): its window
    // takes the art's own shape, as large as the room allows, the paper
    // showing beside it. The moon is a scene, cut around its moon.
    return switch (portrait) {
      RoleFacePortrait(:final role) => Center(
        child: AspectRatio(
          aspectRatio: context.roleArt(role).pixels.aspectRatio,
          child: framed,
        ),
      ),
      MoonFacePortrait() => framed,
    };
  }
}
