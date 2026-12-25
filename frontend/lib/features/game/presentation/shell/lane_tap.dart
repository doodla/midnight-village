import 'package:flutter/widgets.dart';

import '../../../../design_system/primitives/primary_button.dart';
import '../../../../design_system/primitives/sent_tap.dart';
import '../live_game.dart';

/// How the latest tap of a lane stands: whose it is, and how far it has come.
typedef LaneState = ({Object? id, TapState state});

/// [SentTap] over a lane of this phone's taps (04, 08 and 09): what the
/// button shows of the latest one.
mixin LaneTap<W extends StatefulWidget> on SentTap<W> {
  static LaneState of(LiveGame? game, OutboxLane lane) => (
    id: game?.outbox.shown(lane)?.id,
    state: game?.tapOf(lane) ?? TapState.none,
  );

  @protected
  ButtonTap laneTap(LaneState lane) => sentTap(
    lane.id,
    sending: lane.state == TapState.sending,
    lost: lane.state == TapState.lost,
    notStored: lane.state == TapState.notStored,
  );
}
