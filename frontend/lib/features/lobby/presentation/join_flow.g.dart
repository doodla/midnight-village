// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'join_flow.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The ways in from 01, outside any widget so a screen that is swapped
/// mid-way (the sign-in that comes first puts the app in the table's shell)
/// loses nothing:
/// - the name: this device's own guest account when it has that name, else
///   a new guest account with it (the server has no rename);
/// - then a new table (`defaults: "v2"`, always) or a join by code, whose
///   answer is the table's lobby ([LobbySeed]: 02 draws it, no second read);
/// - then the screen `/me/table/` names (02) follows, the answer being where
///   the player sits ([SeatSeed]: nothing is asked after it). Joining a
///   table this player already sits at is no refusal: it is there, and
///   `/me/table/` is read to say so.
/// The account step never makes a second account over a saved one the
/// server has not refused, and one that fails leaves the player signed in as
/// they were, so "Try again" asks for the same name again
/// (`AuthNotifier.createGuest`).

@ProviderFor(JoinFlow)
final joinFlowProvider = JoinFlowProvider._();

/// The ways in from 01, outside any widget so a screen that is swapped
/// mid-way (the sign-in that comes first puts the app in the table's shell)
/// loses nothing:
/// - the name: this device's own guest account when it has that name, else
///   a new guest account with it (the server has no rename);
/// - then a new table (`defaults: "v2"`, always) or a join by code, whose
///   answer is the table's lobby ([LobbySeed]: 02 draws it, no second read);
/// - then the screen `/me/table/` names (02) follows, the answer being where
///   the player sits ([SeatSeed]: nothing is asked after it). Joining a
///   table this player already sits at is no refusal: it is there, and
///   `/me/table/` is read to say so.
/// The account step never makes a second account over a saved one the
/// server has not refused, and one that fails leaves the player signed in as
/// they were, so "Try again" asks for the same name again
/// (`AuthNotifier.createGuest`).
final class JoinFlowProvider
    extends $NotifierProvider<JoinFlow, JoinFlowState> {
  /// The ways in from 01, outside any widget so a screen that is swapped
  /// mid-way (the sign-in that comes first puts the app in the table's shell)
  /// loses nothing:
  /// - the name: this device's own guest account when it has that name, else
  ///   a new guest account with it (the server has no rename);
  /// - then a new table (`defaults: "v2"`, always) or a join by code, whose
  ///   answer is the table's lobby ([LobbySeed]: 02 draws it, no second read);
  /// - then the screen `/me/table/` names (02) follows, the answer being where
  ///   the player sits ([SeatSeed]: nothing is asked after it). Joining a
  ///   table this player already sits at is no refusal: it is there, and
  ///   `/me/table/` is read to say so.
  /// The account step never makes a second account over a saved one the
  /// server has not refused, and one that fails leaves the player signed in as
  /// they were, so "Try again" asks for the same name again
  /// (`AuthNotifier.createGuest`).
  JoinFlowProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'joinFlowProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$joinFlowHash();

  @$internal
  @override
  JoinFlow create() => JoinFlow();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(JoinFlowState value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<JoinFlowState>(value),
    );
  }
}

String _$joinFlowHash() => r'61c09c2fe188ce386ee6c499861652c49e938be1';

/// The ways in from 01, outside any widget so a screen that is swapped
/// mid-way (the sign-in that comes first puts the app in the table's shell)
/// loses nothing:
/// - the name: this device's own guest account when it has that name, else
///   a new guest account with it (the server has no rename);
/// - then a new table (`defaults: "v2"`, always) or a join by code, whose
///   answer is the table's lobby ([LobbySeed]: 02 draws it, no second read);
/// - then the screen `/me/table/` names (02) follows, the answer being where
///   the player sits ([SeatSeed]: nothing is asked after it). Joining a
///   table this player already sits at is no refusal: it is there, and
///   `/me/table/` is read to say so.
/// The account step never makes a second account over a saved one the
/// server has not refused, and one that fails leaves the player signed in as
/// they were, so "Try again" asks for the same name again
/// (`AuthNotifier.createGuest`).

abstract class _$JoinFlow extends $Notifier<JoinFlowState> {
  JoinFlowState build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<JoinFlowState, JoinFlowState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<JoinFlowState, JoinFlowState>,
              JoinFlowState,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
