import 'package:flutter/widgets.dart';

import '../../../../design_system/primitives/primary_button.dart';
import '../../../../design_system/primitives/sent_tap.dart';
import '../live_game.dart';

/// [SentTap] over a lane of this phone's taps (04, 08 and 09): what the
/// button shows of the latest one.
mixin LaneTap<W extends StatefulWidget> on SentTap<W> {
  @protected
  ButtonTap laneTap(LiveGame game, OutboxLane lane) {
    final state = game.tapOf(lane);
    return sentTap(
      game.outbox.shown(lane)?.id,
      sending: state == TapState.sending,
      lost: state == TapState.lost,
      notStored: state == TapState.notStored,
    );
  }
}
