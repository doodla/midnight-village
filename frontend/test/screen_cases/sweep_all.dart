// The whole screen sweep in one file (sweep_run.dart). The suite runs its
// four parts instead (`flutter test` skips a file not named `_test.dart`); a
// deliberate break runs one named state of it (tool/breaks_app_sweep.py),
// which stays here as the catalogue grows and states move between parts.
import 'sweep_run.dart';

void main() => runSweep(1, parts: 1);
