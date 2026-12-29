import 'package:flutter/widgets.dart';

import 'layout/set_words.dart';
import 'primitives/deckle.dart';
import 'primitives/mood.dart';
import 'primitives/paper_surface.dart';

/// Flutter already trims its image cache under pressure. Release the app's
/// spare drawings too. Screens keep their own image handles, and the web
/// bundle keeps the downloaded bytes so revealing a card needs no network.
class ArtMemory with WidgetsBindingObserver {
  @override
  void didHaveMemoryPressure() {
    Mood.forget();
    DeckleBorder.forget();
    PaperSurface.forget();
    KeptMeasures.clear();
  }
}
