/// Why the server closed a line, in a code of its own. Every one of them
/// says "do not dial again by yourself". THE list: a new code is a line here
/// and what is done about it a line in `ReconnectingWebSocket`.
enum CloseCode {
  /// No seat here, or no such table. Sent before the line is accepted, so a
  /// browser is told only that it did not open: what a phone does about it
  /// comes from the read that follows (a 404).
  noSeat(4004),

  /// The host took this player off the table. Nothing is done about it yet.
  takenOff(4010),

  /// The table sleeps (`TableSleep`).
  asleep(4011),

  /// This player left. Nothing is done about it yet.
  left(4012);

  const CloseCode(this.number);

  final int number;

  /// Null: a line that was lost, or closed for no reason of the server's.
  static CloseCode? of(int? number) =>
      values.where((code) => code.number == number).firstOrNull;
}
