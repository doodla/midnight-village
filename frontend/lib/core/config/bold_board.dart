/// The painted village board in place of today's night board (`BoldNight`).
/// Off in every build that does not name it: `--dart-define=BOLD_BOARD=true`.
/// Read in one place, where `NightScreen` builds its board
/// (`bold_board_switch_test.dart`).
const bool boldBoard = bool.fromEnvironment('BOLD_BOARD');
