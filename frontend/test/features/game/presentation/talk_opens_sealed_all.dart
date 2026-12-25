// Every part of the talk opening sealed in one file (talk_opens_sealed_run.dart).
// `flutter test` skips a file not named `_test.dart`: the suite runs its parts; a
// deliberate break runs one named test of it (tool/breaks_app_roles.py).
import 'talk_opens_sealed_run.dart';

void main() => runTalkOpensSealed(null);
