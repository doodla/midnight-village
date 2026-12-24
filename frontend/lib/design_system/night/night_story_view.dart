import 'package:flutter/widgets.dart';

import '../primitives/paper_piece.dart';
import '../primitives/screen_frame.dart';
import '../primitives/story_card.dart';
import '../primitives/twine.dart';
import '../skin/dress_style.dart';
import '../skin/ground.dart';
import '../skin/ground_scope.dart';
import '../skin/skin.dart';
import '../skin/skin_tilt.dart';
import 'night_story.dart';
import 'story_plan.dart';

/// A [NightStory] drawn on one torn sheet: its cards, the threads between
/// them, its one sentence (names in the names' face, wrapping, never cut),
/// then the roles that may have moved your card since, small, over their
/// words. The cards are as large as lets the whole fit the room; where even
/// the smallest do not (a short phone, large text) it scrolls. A screen
/// reader hears it all in words ([NightStory.spoken]).
class NightStoryView extends StatefulWidget {
  const NightStoryView({super.key, required this.story});

  final NightStory story;

  @override
  State<NightStoryView> createState() => _NightStoryViewState();
}

class _NightStoryViewState extends State<NightStoryView> {
  /// What the plan was laid out for: the story (by value), the room, the
  /// text scale and the skin. Anything else (a clock's tick above it) is
  /// not a reason to lay the story out again.
  ({NightStory story, Size room, TextScaler scaler, Skin skin})? _laidFor;
  StoryPlan? _plan;

  StoryPlan _planIn(BuildContext context, Size room) {
    final key = (
      story: widget.story,
      room: room,
      scaler: MediaQuery.textScalerOf(context),
      skin: context.skin,
    );
    if (_laidFor != key) {
      _plan = StoryPlan.of(context, widget.story, room);
      _laidFor = key;
    }
    return _plan!;
  }

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    liveRegion: true,
    label: widget.story.spoken,
    child: ExcludeSemantics(
      // Its own layer: nothing above it repaints the picture.
      child: RepaintBoundary(
        child: LayoutBuilder(
          builder: (context, box) {
            final plan = _planIn(context, box.biggest);
            final picture = _picture(context, plan);
            return plan.fits ? picture : FadingScroll(child: picture);
          },
        ),
      ),
    ),
  );

  Widget _picture(BuildContext context, StoryPlan plan) => SizedBox(
    width: plan.size.width,
    height: plan.size.height,
    child: Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fromRect(
          rect: plan.sheet,
          child: PaperPiece(
            part: PaperPart.scrap,
            id: ('story', widget.story.line.text),
            level: true,
            torn: true,
            child: const SizedBox.expand(),
          ),
        ),
        // What lies on the sheet is on paper: dark threads, dark words.
        Positioned.fill(
          child: GroundScope(
            ground: GroundKind.paper,
            child: Builder(builder: (context) => _onSheet(context, plan)),
          ),
        ),
      ],
    ),
  );

  Widget _onSheet(BuildContext context, StoryPlan plan) {
    final skin = context.skin;
    final ink = context.ground.text;
    // Laid out exactly as the plan measured it (no inherited style), so it
    // wraps where the plan said.
    Widget words(Rect rect, TextSpan text) => Positioned.fromRect(
      rect: rect,
      child: RichText(
        text: text,
        textAlign: TextAlign.center,
        textScaler: MediaQuery.textScalerOf(context),
      ),
    );
    return Stack(
      clipBehavior: Clip.none,
      children: [
        for (final (ref, rect) in plan.cards)
          Positioned.fromRect(
            rect: rect,
            child: Transform.rotate(
              angle: skin.tilt.angle(
                Tilt.seededRow(widget.story.cardAt(ref).label),
              ),
              child: StoryCardFace(
                label: widget.story.cardAt(ref).label,
                role: widget.story.cardAt(ref).role,
                face: widget.story.cardAt(ref).face,
                width: rect.width,
                windowHeight: plan.window,
                headerHeight: plan.headers[ref.row],
                stripHeight: plan.strip,
              ),
            ),
          ),
        for (final (route, kind, head) in plan.threads)
          Positioned.fill(
            child: Twine(route: route, kind: kind, head: head),
          ),
        words(plan.slip, StoryPlan.sentence(context, widget.story, ink)),
        for (final (i, rect) in plan.movers.indexed)
          Positioned.fromRect(
            rect: rect,
            child: StoryCardFace(
              label: '',
              role: widget.story.movers[i],
              width: rect.width,
              windowHeight: plan.moverWindow,
              headerHeight: StoryCardFace.inset,
              stripHeight: plan.strip,
            ),
          ),
        if (plan.moved case final moved?)
          words(moved, StoryPlan.movedWords(context, ink)),
      ],
    );
  }
}
