// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'live_game.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// A game for the shell's screens, keyed by game id. The game id comes from
/// `/me/table/` (`tableScreenProvider`), so a new deal replaces this game.
///
/// Server state in: `/me/` fetches go out one at a time (a request made
/// while one is out runs once after it), so a reply can never overtake a
/// newer one. A failed fetch is made again with backoff until one succeeds;
/// socket events only ask for a fetch or update a value `/me/` holds in the
/// same form ([GameEvent]); reconnect, resume and the stage's deadline fetch
/// too. The screen is a function of fetched state alone.
///
/// Taps out: through the [Outbox], one tap per kind on its way, later taps
/// coalescing to the latest, each keyed to its stage (and turn) and dropped
/// when that ends. One without an answer is sent again until the server has
/// it ([TapSending]). The shown state is derived from it.
///
/// A copy that reaches the server late cannot undo a newer tap: a choose says
/// how many came before it, a ready and a vote when they were tapped
/// (contract, section 9).
///
/// Riverpod's own retry is off ([noRetry]): this notifier retries its
/// fetches itself, and a Riverpod rebuild would drop the taps in flight.

@ProviderFor(LiveGameNotifier)
final liveGameProvider = LiveGameNotifierFamily._();

/// A game for the shell's screens, keyed by game id. The game id comes from
/// `/me/table/` (`tableScreenProvider`), so a new deal replaces this game.
///
/// Server state in: `/me/` fetches go out one at a time (a request made
/// while one is out runs once after it), so a reply can never overtake a
/// newer one. A failed fetch is made again with backoff until one succeeds;
/// socket events only ask for a fetch or update a value `/me/` holds in the
/// same form ([GameEvent]); reconnect, resume and the stage's deadline fetch
/// too. The screen is a function of fetched state alone.
///
/// Taps out: through the [Outbox], one tap per kind on its way, later taps
/// coalescing to the latest, each keyed to its stage (and turn) and dropped
/// when that ends. One without an answer is sent again until the server has
/// it ([TapSending]). The shown state is derived from it.
///
/// A copy that reaches the server late cannot undo a newer tap: a choose says
/// how many came before it, a ready and a vote when they were tapped
/// (contract, section 9).
///
/// Riverpod's own retry is off ([noRetry]): this notifier retries its
/// fetches itself, and a Riverpod rebuild would drop the taps in flight.
final class LiveGameNotifierProvider
    extends $AsyncNotifierProvider<LiveGameNotifier, LiveGame> {
  /// A game for the shell's screens, keyed by game id. The game id comes from
  /// `/me/table/` (`tableScreenProvider`), so a new deal replaces this game.
  ///
  /// Server state in: `/me/` fetches go out one at a time (a request made
  /// while one is out runs once after it), so a reply can never overtake a
  /// newer one. A failed fetch is made again with backoff until one succeeds;
  /// socket events only ask for a fetch or update a value `/me/` holds in the
  /// same form ([GameEvent]); reconnect, resume and the stage's deadline fetch
  /// too. The screen is a function of fetched state alone.
  ///
  /// Taps out: through the [Outbox], one tap per kind on its way, later taps
  /// coalescing to the latest, each keyed to its stage (and turn) and dropped
  /// when that ends. One without an answer is sent again until the server has
  /// it ([TapSending]). The shown state is derived from it.
  ///
  /// A copy that reaches the server late cannot undo a newer tap: a choose says
  /// how many came before it, a ready and a vote when they were tapped
  /// (contract, section 9).
  ///
  /// Riverpod's own retry is off ([noRetry]): this notifier retries its
  /// fetches itself, and a Riverpod rebuild would drop the taps in flight.
  LiveGameNotifierProvider._({
    required LiveGameNotifierFamily super.from,
    required String super.argument,
  }) : super(
         retry: noRetry,
         name: r'liveGameProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$liveGameNotifierHash();

  @override
  String toString() {
    return r'liveGameProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  LiveGameNotifier create() => LiveGameNotifier();

  @override
  bool operator ==(Object other) {
    return other is LiveGameNotifierProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$liveGameNotifierHash() => r'a6ccbcf50800c950b1d80456b19cd723c48d5b14';

/// A game for the shell's screens, keyed by game id. The game id comes from
/// `/me/table/` (`tableScreenProvider`), so a new deal replaces this game.
///
/// Server state in: `/me/` fetches go out one at a time (a request made
/// while one is out runs once after it), so a reply can never overtake a
/// newer one. A failed fetch is made again with backoff until one succeeds;
/// socket events only ask for a fetch or update a value `/me/` holds in the
/// same form ([GameEvent]); reconnect, resume and the stage's deadline fetch
/// too. The screen is a function of fetched state alone.
///
/// Taps out: through the [Outbox], one tap per kind on its way, later taps
/// coalescing to the latest, each keyed to its stage (and turn) and dropped
/// when that ends. One without an answer is sent again until the server has
/// it ([TapSending]). The shown state is derived from it.
///
/// A copy that reaches the server late cannot undo a newer tap: a choose says
/// how many came before it, a ready and a vote when they were tapped
/// (contract, section 9).
///
/// Riverpod's own retry is off ([noRetry]): this notifier retries its
/// fetches itself, and a Riverpod rebuild would drop the taps in flight.

final class LiveGameNotifierFamily extends $Family
    with
        $ClassFamilyOverride<
          LiveGameNotifier,
          AsyncValue<LiveGame>,
          LiveGame,
          FutureOr<LiveGame>,
          String
        > {
  LiveGameNotifierFamily._()
    : super(
        retry: noRetry,
        name: r'liveGameProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// A game for the shell's screens, keyed by game id. The game id comes from
  /// `/me/table/` (`tableScreenProvider`), so a new deal replaces this game.
  ///
  /// Server state in: `/me/` fetches go out one at a time (a request made
  /// while one is out runs once after it), so a reply can never overtake a
  /// newer one. A failed fetch is made again with backoff until one succeeds;
  /// socket events only ask for a fetch or update a value `/me/` holds in the
  /// same form ([GameEvent]); reconnect, resume and the stage's deadline fetch
  /// too. The screen is a function of fetched state alone.
  ///
  /// Taps out: through the [Outbox], one tap per kind on its way, later taps
  /// coalescing to the latest, each keyed to its stage (and turn) and dropped
  /// when that ends. One without an answer is sent again until the server has
  /// it ([TapSending]). The shown state is derived from it.
  ///
  /// A copy that reaches the server late cannot undo a newer tap: a choose says
  /// how many came before it, a ready and a vote when they were tapped
  /// (contract, section 9).
  ///
  /// Riverpod's own retry is off ([noRetry]): this notifier retries its
  /// fetches itself, and a Riverpod rebuild would drop the taps in flight.

  LiveGameNotifierProvider call(String gameId) =>
      LiveGameNotifierProvider._(argument: gameId, from: this);

  @override
  String toString() => r'liveGameProvider';
}

/// A game for the shell's screens, keyed by game id. The game id comes from
/// `/me/table/` (`tableScreenProvider`), so a new deal replaces this game.
///
/// Server state in: `/me/` fetches go out one at a time (a request made
/// while one is out runs once after it), so a reply can never overtake a
/// newer one. A failed fetch is made again with backoff until one succeeds;
/// socket events only ask for a fetch or update a value `/me/` holds in the
/// same form ([GameEvent]); reconnect, resume and the stage's deadline fetch
/// too. The screen is a function of fetched state alone.
///
/// Taps out: through the [Outbox], one tap per kind on its way, later taps
/// coalescing to the latest, each keyed to its stage (and turn) and dropped
/// when that ends. One without an answer is sent again until the server has
/// it ([TapSending]). The shown state is derived from it.
///
/// A copy that reaches the server late cannot undo a newer tap: a choose says
/// how many came before it, a ready and a vote when they were tapped
/// (contract, section 9).
///
/// Riverpod's own retry is off ([noRetry]): this notifier retries its
/// fetches itself, and a Riverpod rebuild would drop the taps in flight.

abstract class _$LiveGameNotifier extends $AsyncNotifier<LiveGame> {
  late final _$args = ref.$arg as String;
  String get gameId => _$args;

  FutureOr<LiveGame> build(String gameId);
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<AsyncValue<LiveGame>, LiveGame>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<LiveGame>, LiveGame>,
              AsyncValue<LiveGame>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, () => build(_$args));
  }
}
