import 'package:flutter/services.dart';

import '../core/healing/healing.dart';

/// A local file or a supplied bundle has no browser cache to bypass.
Future<ByteData> fetchPictureBytes(
  AssetBundle bundle,
  String key, {
  required bool refresh,
}) => bundle.load(key).timeout(const HealTiming().lostAfter);
