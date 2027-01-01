import 'package:flutter/painting.dart';
import 'package:flutter/scheduler.dart';

import '../load_once_bundle.dart';

void warmArtDecoder() {}

ExactAssetImage artAsset(String path, int width) => ArtAsset(path);

Future<void> yieldForArt() => SchedulerBinding.instance.endOfFrame;
