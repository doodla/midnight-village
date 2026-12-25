import 'package:flutter/widgets.dart';

import '../../../../design_system/copy/copy.dart';
import '../../../../design_system/primitives/notice.dart';

/// This phone cannot reach the server: said by the screen's own lantern
/// going out (`LostSign`, `ScreenLantern`), which takes no room, so the seat
/// and the screen stay exactly as they are; it heals by itself when it is
/// back.
class OfflineBanner extends StatelessWidget {
  const OfflineBanner({super.key});

  @override
  Widget build(BuildContext context) => const Positioned(
    left: 0,
    top: 0,
    child: LostSign(spoken: BannerCopy.offline),
  );
}
