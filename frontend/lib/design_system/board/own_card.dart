import 'package:flutter/widgets.dart';

import '../copy/copy.dart';
import '../faces/face_content.dart';
import '../faces/held_face.dart';
import '../primitives/hold_press.dart';
import '../teach/cue_wave.dart';
import 'board_card.dart';
import 'board_hung.dart';
import 'board_places.dart';
import 'board_words.dart';
import 'own_card_open.dart';
import 'pick_card.dart';

final _closed = ValueNotifier(false);

/// The viewer's own card, as it hangs and on its way into the hand. Its [face]
/// is built only while the card is open or on its way, from what [face] says
/// then.
Widget ownCard(
  BuildContext context,
  Hung hung,
  OwnCardOpen open, {
  required FaceContent Function() face,
  required ({Widget back, Widget sign, Widget sheet}) made,
  required Animation<double> press,
  required ScrollController slide,
  required bool picked,
  required int lifts,
}) {
  final places = hung.places;
  final rest = places.cardAt(hung.own);
  final hand = places.hand(HeldFace.readable(context));
  return Positioned.fill(
    key: const ValueKey('hand'),
    child: IgnorePointer(
      child: ExcludeSemantics(
        child: RepaintBoundary(
          // In the hand a picked card wears no tick.
          child: ValueListenableBuilder(
            valueListenable: picked ? open.faced : _closed,
            builder: (context, faced, child) => PickCard(
              at: rest,
              spread: true,
              press: press,
              picked: picked && !faced,
              lift: places.lift,
              child: child!,
            ),
            child: CueWave(
              key: ValueKey(lifts),
              play: lifts > 0,
              index: 0,
              distance: CueWave.boardLift,
              child: ValueListenableBuilder(
                valueListenable: open.faced,
                builder: (context, faced, _) => HandCard(
                  open: open.way,
                  back: made.back,
                  sheet: made.sheet,
                  face: faced
                      ? OwnFront(
                          face(),
                          larger: BoardPlaces.larger(hand),
                          slide: slide,
                        )
                      : null,
                  sign: made.sign,
                  signAt: hung.signAt(hung.own),
                  rest: rest,
                  hand: hand,
                  tilt: 0,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// What the open card's face will draw, taken in while the board stands still:
/// its pictures alone, unseen, under the card's own back.
Widget ownPictures(BuildContext context, Hung hung, FaceContent face) =>
    Positioned.fromRect(
      key: const ValueKey('taken in'),
      rect: Rect.fromCenter(
        center: hung.places.friends[hung.own],
        width: 1,
        height: 1,
      ),
      child: TakenIn(HeldFace.pictures(context, face)),
    );

/// The open card takes the finger on it: nothing under it is ever chosen.
Widget openCardTouch(
  Rect hand,
  OwnCardOpen open,
  HoldSlide slide,
  FaceContent face,
) => Positioned.fromRect(
  key: const ValueKey('open card'),
  rect: hand,
  child: ValueListenableBuilder(
    valueListenable: open.lies,
    builder: (context, lies, _) => !lies
        ? const SizedBox.shrink()
        : Stack(
            fit: StackFit.expand,
            children: [
              FaceAloud(shown: open.lies, content: face),
              Semantics(
                button: true,
                label: RoleSheetCopy.close,
                onTap: open.leave,
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  excludeFromSemantics: true,
                  onTap: open.leave,
                  onVerticalDragStart: (_) => slide.start(),
                  onVerticalDragUpdate: (drag) =>
                      slide.follow(drag.localPosition.dy),
                ),
              ),
            ],
          ),
  ),
);
