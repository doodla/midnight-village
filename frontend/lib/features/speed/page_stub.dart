import 'dart:async';

/// Not the web (the tests): a screen of 60 pictures a second.
void eachPicture(bool Function(double now) then) {
  Timer.periodic(const Duration(milliseconds: 16), (timer) {
    if (!then(timer.tick * 16)) timer.cancel();
  });
}

Map<String, Object?> visitFacts() => const {};

void tellPage(String json) {}
