import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:midnight_village/design_system/faces/face_content.dart';
import 'package:midnight_village/design_system/faces/night_report.dart';
import 'package:midnight_village/design_system/faces/reading_time.dart';
import 'package:midnight_village/design_system/models/role.dart';
import 'package:midnight_village/design_system/night/choose_prompt.dart';

import '../../helpers/sheet/story_samples.dart';

void main() {
  Duration time(String night) {
    final me = turnOver(allNights[night]!());
    return NightReport.fromMe(me)
        .you(ChoosePrompt.fromMe(me), talk: true)
        .readingTime(TextScaler.noScaling);
  }

  test('the card after the night is timed by its news, not by the words read '
      'when it was dealt', () {
    final whole = FaceContent.roleText(
      RoleId.troublemaker,
    ).readingTime(TextScaler.noScaling);
    for (final night in ['troublemaker', 'drunk', 'insomniac-same']) {
      expect(time(night), lessThan(whole), reason: night);
    }
  });

  test('a new card takes longer to read than her own, still there', () {
    expect(time('insomniac-changed'), greaterThan(time('insomniac-same')));
  });
}
