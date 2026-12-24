import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../feel/phase_change.dart';
import '../layout/space.dart';
import '../skin/art_set.dart';
import '../skin/dress.dart';
import '../skin/ground.dart';
import '../skin/ground_scope.dart';
import '../skin/skin.dart';
import '../skin/system_bars.dart';
import 'art_picture.dart';
import 'cut_title.dart';
import 'hanging_lantern.dart';
import 'layered_art.dart';
import 'mood.dart';
import 'paper_light.dart';
import 'screen_lantern.dart';

part 'screen_frame_layout.dart';

/// How a picture sits across the top of a screen, from the mocks. All three
/// grow by the status bar's height, so on a phone with a notch the picture
/// still reaches the top and the body still starts below the bar.
enum TopArtLayout {
  /// A scene (S01 Join, S05 the village sleeps): 330 tall, the body from 282,
  /// fading from 160.
  scene(height: 330, bodyTop: 282, fadeFrom: 160),

  /// A strip (S02 the table): 180 tall, the body from 118, fading from 80.
  banner(height: 180, bodyTop: 118, fadeFrom: 80),

  /// A backdrop behind the whole top of the screen (S04 your card): 520 tall,
  /// the body from 52, fading from 300.
  backdrop(height: 520, bodyTop: 52, fadeFrom: 300, edge: 322),

  /// A scene placed by the page alone (S01 Join and the opening wait): the
  /// whole picture at the page's width, its foot [artFoot] above the body's
  /// foot, so 01's title stands in its grass (the owner's pick, 29 November
  /// 2026), and its top off the page where that leaves no room. It never
  /// moves with the body's height or the keyboard; the body sits at the
  /// page's foot (by its held shape, `HeldBox`, where it has one) and
  /// scrolls over it when it cannot fit.
  fill(height: 330, bodyTop: 230, fadeFrom: 160, artFoot: 295),

  /// A quiet strip behind a title (S06 the night board): 170 tall, the body
  /// from the top margin (where a screen with no picture starts it), the
  /// picture under a veil of the ground so the title is the loudest thing,
  /// fading from 100.
  strip(height: 170, bodyTop: Space.screenTop, fadeFrom: 100, veil: 0.5);

  const TopArtLayout({
    required this.height,
    required this.bodyTop,
    required this.fadeFrom,
    this.veil = 0,
    this.artFoot = 0,
    this.edge = 0,
  });

  final double height;
  final double bodyTop;
  final double fadeFrom;

  /// [fill]: how far above the body's foot the picture's foot stands.
  final double artFoot;

  /// How much of the ground lies over the whole picture (0 none), for a
  /// picture that must stay behind what is written on it.
  final double veil;

  /// Where the picture's lower edge stands, below the body's top (0: it has
  /// none): a lantern hung there hangs from it (`LanternEdge`).
  final double edge;
}

/// Marks everything built under a [ScreenFrame]: the context a sheet or a
/// dialog is opened from must be under one (`showSkinSheet` asserts it), for
/// that is where the screen's dress, ground and light are declared. A State's
/// own `context`, above the frame it builds, is not (it showed a card's sheet
/// plain on a paper page): open from a widget the frame's body holds, or a
/// `Builder` in it.
class FrameMark extends InheritedWidget {
  const FrameMark({super.key, required super.child});

  /// Whether [context] is under a [ScreenFrame].
  static bool under(BuildContext context) =>
      context.getInheritedWidgetOfExactType<FrameMark>() != null;

  @override
  bool updateShouldNotify(FrameMark old) => false;
}

/// A whole screen, laid out as a stack.
///
/// Design brief section 3, rule 6: an optional top (a picture behind the body's start, or a band in
/// [topSlot]), the [body] (scrolling when it does not fit, with the ground
/// fading in over its lower edge while there is more below), and [actions]
/// pinned to the bottom. Each part starts where the one above ends, so larger
/// text pushes things down instead of overlapping. On a wide screen the phone
/// layout is centred and the ground fills the rest.
///
/// Screens never build their own Scaffold: anything that must run edge to
/// edge at the top (the sun, the vote's band, the count's band) goes in
/// [topSlot], which scrolls with the body and reaches under the status bar.
class ScreenFrame extends StatelessWidget {
  const ScreenFrame({
    super.key,
    required this.ground,
    required this.body,
    this.actions = const [],
    this.topArt,
    this.topScene,
    this.topSceneFrom,
    this.topArtExtra = 0,
    this.topArtLayout = TopArtLayout.scene,
    this.onArt,
    this.artFoot,
    this.topSlot,
    this.actionGap = Space.mdPlus,
    this.fitsHeight = false,
    this.minBodyHeight,
    this.foot,
    this.dress,
    this.mood,
    this.moodLight = MoodLight.standard,
    this.bleed = false,
    this.actionsFollow = false,
    this.footAir = 0,
    this.actionsUnderKeyboard = false,
    this.bodyOver = false,
  }) : assert(
         topScene == null || topArt == null,
         'A screen has a top picture or a layered one, not both.',
       ),
       assert(
         topScene == null ||
             topArtLayout == TopArtLayout.backdrop ||
             topArtLayout == TopArtLayout.strip,
         'A layered top picture is a backdrop or a strip.',
       );

  /// The widest the phone layout gets.
  static const maxWidth = 440.0;

  /// The gap between the [topSlot] and a body that is not [bleed].
  static const underSlot = Space.lg;

  final GroundKind ground;
  final Widget body;

  /// Stacked at the bottom, full width, primary action first (or the
  /// progress line under it, as the mocks have).
  final List<Widget> actions;

  /// A picture across the top, under the status bar, fading into the ground.
  final ArtImage? topArt;

  /// The same, drawn in layers ([LayeredArt]): at rest the flat picture it
  /// was cut from; a scene that brings the screen in moves its layers.
  final LayeredSceneId? topScene;

  /// With [topScene] as a strip: the canvas row it starts at
  /// ([LayeredArt.from]).
  final double? topSceneFrom;

  /// A picture taller than its layout by this much (the body does not move):
  /// where a screen has air to spare, the picture takes it.
  final double topArtExtra;
  final TopArtLayout topArtLayout;

  /// With [TopArtLayout.fill]: what lies on the picture, its top centred on
  /// a spot of it (a share of the picture's width and height), kept inside
  /// the page's gutters. It stays with the picture.
  final (Offset, Widget)? onArt;

  /// With [TopArtLayout.fill]: how far above the body's foot the picture's
  /// foot stands, where the body is lower than 01's form
  /// ([TopArtLayout.artFoot], which is 01's).
  final double? artFoot;

  /// A full-width part above the body (`ClockBanner`), under the status
  /// bar; it lays out its own safe-area inset. With a top picture, the
  /// picture lies behind it and the body starts under it.
  final Widget? topSlot;

  /// Between the pinned actions.
  final double actionGap;

  /// The body is given the height above the actions and does not scroll: a
  /// body that sizes itself to that height (the night board, whose every
  /// card must be on screen).
  final bool fitsHeight;

  /// With [fitsHeight] under a [topSlot]: the least height the body is
  /// given. Where the slot leaves less (a short phone, large text), the
  /// slot and the body scroll together, the body at this height, rather
  /// than overflow.
  final double? minBodyHeight;

  /// With [minBodyHeight]: drawn under the body and never scrolled with it,
  /// so where the slot and the body scroll together the button on it stays
  /// on the screen (08 and 09's cobbles, `SquareFoot`).
  final Widget? foot;

  /// How the screen is dressed: [Dress.plain] (the look the game has today)
  /// or [Dress.paper] (torn, grained, pinned paper in a mood of light). The
  /// frame declares it ([DressScope]); every shared part below reads it, and a
  /// screen draws nothing of the dress itself. Null: as the screen above it
  /// is (plain, unless a [DressScope] above says otherwise: a preview, a
  /// test). Only [Dress.paper] draws the [mood]: the light the screen stands
  /// in (the ground's own, night or day, unless the screen says otherwise:
  /// the results' dawn).
  final Dress? dress;
  final MoodKind? mood;

  /// Where a lantern's pool lies on the screen ([MoodKind.lantern]).
  final MoodLight moodLight;

  /// The body runs edge to edge under the [topSlot] and down to the screen's
  /// foot (08's square: the board, and the cobbles under its button): no
  /// gutters, no gap under the band, no margin at the foot. Such a body keeps
  /// clear of the navigation bar itself.
  final bool bleed;

  /// With [TopArtLayout.fill]: the [actions] are not pinned but follow the
  /// body inside the scroll, at the foot of the page when it all fits and
  /// below the body, reached by scrolling, when it does not (01's numbers and
  /// "Get the app": quiet lines that must never take the room a button
  /// needs on a short phone or above the keyboard).
  final bool actionsFollow;

  /// The air the last of the [actions] brings under its own words (a line
  /// with a 48 px reach): with [actionsFollow] it counts as part of the
  /// margin at the foot, so the reach costs the page no height and the
  /// picture stands where it did.
  final double footAir;

  /// With [actionsFollow]: the keyboard comes up over the [actions], which
  /// are reached by scrolling, and moves the body only when it reaches it.
  final bool actionsUnderKeyboard;

  /// Between the foot of a body that [fitsHeight] and the [actions].
  static const overActions = Space.md + Space.xs;

  /// The body is painted over the [actions], where a part of it comes down
  /// that far (04's card while it is held).
  final bool bodyOver;

  @override
  Widget build(BuildContext context) => DressScope(
    dress: dress ?? DressScope.of(context),
    child: FrameMark(child: Builder(builder: _build)),
  );

  static MoodKind? _moodOf(GroundKind ground) => switch (ground) {
    GroundKind.night => MoodKind.night,
    GroundKind.day => MoodKind.day,
    GroundKind.paper => null,
  };

  /// The light of a dressed screen (null: plain, or the paper ground, which
  /// has none).
  MoodKind? _moodKind(BuildContext context) =>
      context.dress.isPaper ? mood ?? _moodOf(ground) : null;

  /// What the pictures and the body's lower edge fade into: the ground (on a
  /// dressed screen the mood's own, so no seam shows where a fade ends).
  Color _fade(BuildContext context, Ground colors) =>
      switch (_moodKind(context)) {
        final kind? => Mood.fadeOf(kind, context.skin.mood),
        null => colors.ground,
      };

  Widget _build(BuildContext context) {
    final colors = context.skin.ground(ground);
    final safeTop = MediaQuery.paddingOf(context).top;
    final art = topArt;
    final scene = topScene;
    final slot = switch (topSlot) {
      final slot? => LanternEdge(child: slot),
      null => null,
    };

    final padded = bleed
        ? EdgeInsets.zero
        : const EdgeInsets.symmetric(horizontal: Space.gutter);
    final under = bleed ? 0.0 : underSlot;
    // With no actions (which keep clear of the navigation bar themselves),
    // the body's end stays above it: the screen runs under the bars.
    final bottom = bleed
        ? 0.0
        : actions.isEmpty
        ? Space.screenBottom + MediaQuery.paddingOf(context).bottom
        : Space.md;
    final Widget top;
    if (art != null && topArtLayout == TopArtLayout.fill) {
      final follow = actionsFollow && actions.isNotEmpty;
      final foot = follow
          ? Space.screenBottom - footAir + MediaQuery.paddingOf(context).bottom
          : bottom;
      // Read above the frame's own scaffold, which takes the keyboard off
      // the height it gives the body: the page is the screen without it.
      final keyboard = MediaQuery.viewInsetsOf(context).bottom;
      final under = follow && actionsUnderKeyboard;
      return _frame(
        context,
        colors,
        LayoutBuilder(
          builder: (context, box) => Stack(
            fit: StackFit.expand,
            children: [
              _FillArt(
                art: art,
                width: box.maxWidth,
                foot: box.maxHeight + keyboard - foot - (follow ? footAir : 0),
                fadeTo: _fade(context, colors),
                on: onArt,
                above: artFoot ?? TopArtLayout.fill.artFoot,
              ),
              _ScrollBody(
                fadeTo: _fade(context, colors),
                bottom: foot,
                // The body stands on the margin: the fade keeps to it.
                fade: under ? Space.screenBottom : _ScrollBody.fadeMost,
                child: _AtFoot(
                  minHeight: box.maxHeight - foot,
                  rest: under ? box.maxHeight + keyboard - foot : null,
                  bodyMost: box.maxHeight - foot - footAir,
                  top: safeTop,
                  children: [
                    // With lines following it, the body keeps clear of the
                    // fade that says there is more below.
                    BodyRoom(
                      height:
                          box.maxHeight -
                          safeTop -
                          foot -
                          (under
                              ? footAir
                              : follow
                              ? _ScrollBody.fadeMost
                              : 0),
                      keyboard: keyboard > 0,
                      child: Padding(padding: padded, child: body),
                    ),
                    if (follow)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(
                          Space.gutter,
                          overActions,
                          Space.gutter,
                          0,
                        ),
                        child: _actions,
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }
    if (art != null || scene != null) {
      final layout = topArtLayout;
      top = Stack(
        clipBehavior: bodyOver ? Clip.none : Clip.hardEdge,
        children: [
          SizedBox(
            height: layout.height + topArtExtra + safeTop,
            width: double.infinity,
            child: _TopArt(
              picture: art != null
                  ? ArtPicture(art)
                  : LayeredArt(
                      scene!,
                      from: topSceneFrom,
                      led: layout == TopArtLayout.backdrop,
                    ),
              fadeTo: _fade(context, colors),
              fadeFrom:
                  (layout.fadeFrom + topArtExtra + safeTop) /
                  (layout.height + topArtExtra + safeTop),
              veil: layout.veil,
            ),
          ),
          if (layout.edge > 0)
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: layout.bodyTop + layout.edge + safeTop,
              child: const LanternEdge(child: SizedBox.expand()),
            ),
          if (slot == null)
            Padding(
              padding: padded.copyWith(top: layout.bodyTop + safeTop),
              child: body,
            )
          else if (fitsHeight && minBodyHeight != null)
            _slotThenLeast(
              context,
              colors,
              slot,
              Padding(
                padding: padded.copyWith(top: under),
                child: body,
              ),
              under,
            )
          else
            _slotThenBody(
              slot,
              Padding(
                padding: padded.copyWith(top: under),
                child: body,
              ),
            ),
        ],
      );
    } else if (slot != null && fitsHeight && minBodyHeight != null) {
      final rest = Padding(
        padding: padded.copyWith(top: under),
        child: body,
      );
      final least = _slotThenLeast(context, colors, slot, rest, under);
      return _frame(
        context,
        colors,
        Padding(
          padding: EdgeInsets.only(bottom: bottom),
          child: switch (foot) {
            null => least,
            final foot => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(child: least),
                Padding(padding: padded, child: foot),
              ],
            ),
          },
        ),
      );
    } else if (slot != null) {
      top = _slotThenBody(
        slot,
        Padding(
          padding: padded.copyWith(top: under),
          child: body,
        ),
      );
    } else {
      top = Padding(
        padding: padded.copyWith(top: Space.screenTop + safeTop),
        child: body,
      );
    }

    return _frame(
      context,
      colors,
      fitsHeight
          ? Padding(
              padding: EdgeInsets.only(bottom: bottom),
              child: LanternEdge(child: top),
            )
          : _ScrollBody(
              fadeTo: _fade(context, colors),
              bottom: bottom,
              child: LanternEdge(child: top),
            ),
    );
  }

  Widget get _actions => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: actionGap,
    children: actions,
  );

  /// The [slot], and under it [rest] given what is left under the slot but
  /// at least [minBodyHeight]: where that is more, the two scroll together.
  Widget _slotThenLeast(
    BuildContext context,
    Ground colors,
    Widget slot,
    Widget rest,
    double under,
  ) => LayoutBuilder(
    builder: (context, box) => _ScrollBody(
      fadeTo: _fade(context, colors),
      bottom: 0,
      child: _SlotThenRest(
        viewport: box.maxHeight,
        minRest: minBodyHeight! + under,
        children: [slot, rest],
      ),
    ),
  );

  /// The [slot], and under it [rest]: a body that sizes itself to the
  /// height is given what is left under the slot.
  Widget _slotThenBody(Widget slot, Widget rest) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: fitsHeight ? MainAxisSize.max : MainAxisSize.min,
    children: [
      slot,
      if (fitsHeight) Expanded(child: rest) else rest,
    ],
  );

  /// The screen around [main] (what goes above the pinned actions).
  Widget _frame(BuildContext context, Ground colors, Widget main) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: systemBarsOver(colors),
      child: _scaffold(context, colors, main),
    );
  }

  Widget _scaffold(BuildContext context, Ground colors, Widget main) {
    final light = _moodKind(context);
    final ink = ChangeScope.maybeOf(context)?.ground;
    final parts = [
      // A lost sign among the actions hangs from the foot of what
      // the body shows, or where the body is cut off when it runs on.
      Expanded(
        child: ChangePart(
          name: ScreenPart.body,
          child: LanternEdge(child: main),
        ),
      ),
      if (actions.isNotEmpty &&
          !(actionsFollow && topArtLayout == TopArtLayout.fill))
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              Space.gutter,
              Space.xs,
              Space.gutter,
              Space.screenBottom,
            ),
            child: ChangePart(name: ScreenPart.foot, child: _actions),
          ),
        ),
    ];
    final stack = ScreenLantern(
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (light != null)
            Mood(
              kind: light,
              // A screen with a picture of its own has no need of the village
              // behind it.
              scene: topArt == null && topScene == null,
              light: moodLight,
              ink: ink,
            )
          else if (ink != null)
            CustomPaint(painter: GroundPaint(colors.ground, ink)),
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: maxWidth),
              // The top runs under the status bar: each kind of top clears it
              // by itself (above).
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                // What is painted last lies on top.
                verticalDirection: bodyOver
                    ? VerticalDirection.up
                    : VerticalDirection.down,
                children: bodyOver ? parts.reversed.toList() : parts,
              ),
            ),
          ),
        ],
      ),
    );
    return Scaffold(
      backgroundColor: ink == null ? colors.ground : Colors.transparent,
      body: GroundScope(
        ground: ground,
        child: light == null
            ? stack
            : PaperLight(
                lean: Mood.leanOf(light, context.skin.mood),
                child: stack,
              ),
      ),
    );
  }
}
