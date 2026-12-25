import 'package:flutter/widgets.dart';

import '../primitives/story_card.dart';
import '../primitives/twine.dart';
import '../skin/skin.dart';
import '../skin/skin_tilt.dart';
import 'night_story.dart';
import 'story_plan.dart';
import 'story_slip.dart';

/// A [NightStory] drawn: its cards over a slip ([StorySlip]) that says what
/// happened and how you win now. The cards are as large as lets the whole fit
/// the room, or chips where that is too small ([StoryPlan]); where even those
/// do not, the slip's last lines slide in it. A screen reader hears the sentence,
/// every card, then the win ([NightStory.spoken]).
class NightStoryView extends StatefulWidget {
  const NightStoryView({super.key, required this.story, this.slide});

  final NightStory story;

  /// Slides what its room does not show.
  final ScrollController? slide;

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
            // The words at the size the plan set them.
            final picture = MediaQuery(
              data: MediaQuery.of(context).copyWith(textScaler: plan.scaler),
              child: _picture(context, plan),
            );
            return plan.size.height <= box.maxHeight + 0.5
                ? picture
                : SingleChildScrollView(
                    controller: widget.slide,
                    child: picture,
                  );
          },
        ),
      ),
    ),
  );

  Widget _picture(BuildContext context, StoryPlan plan) {
    final skin = context.skin;
    return SizedBox(
      width: plan.size.width,
      height: plan.size.height,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          for (final (ref, rect) in plan.cards)
            Positioned.fromRect(
              rect: rect,
              child: Transform.rotate(
                angle: skin.tilt.angle(
                  Tilt.seededRow(widget.story.cardAt(ref).label),
                ),
                child: _card(plan, ref, rect),
              ),
            ),
          for (final (route, kind, head) in plan.threads)
            Positioned.fill(
              child: Twine(route: route, kind: kind, head: head),
            ),
          Positioned.fromRect(
            rect: plan.slip,
            child: MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: plan.slipScaler),
              child: StorySlip(
                story: widget.story,
                said: plan.said,
                unplayed: plan.unplayed,
                since: plan.since,
                tight: plan.tight,
                whole: plan.fits,
                slide: widget.slide,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _card(StoryPlan plan, StoryRef ref, Rect rect) {
    final card = widget.story.cardAt(ref);
    return plan.chips
        ? StoryChip(
            label: card.label,
            role: card.role,
            face: card.face,
            faceHeight: plan.window,
            line: plan.line,
          )
        : StoryCardFace(
            label: card.label,
            role: card.role,
            face: card.face,
            width: rect.width,
            windowHeight: plan.window,
            headerHeight: plan.headers[ref]!,
            stripHeight: plan.strip,
          );
  }
}
