// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'phone_settings.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// This phone's settings. Vibration is obeyed at one place, [Haptics.on]; less
/// movement by all the app draws (`LessMovement`, round the whole app) and by
/// Flutter's own animations ([ChosenMovement]).

@ProviderFor(PhoneSettingsStore)
final phoneSettingsProvider = PhoneSettingsStoreProvider._();

/// This phone's settings. Vibration is obeyed at one place, [Haptics.on]; less
/// movement by all the app draws (`LessMovement`, round the whole app) and by
/// Flutter's own animations ([ChosenMovement]).
final class PhoneSettingsStoreProvider
    extends $NotifierProvider<PhoneSettingsStore, PhoneSettings> {
  /// This phone's settings. Vibration is obeyed at one place, [Haptics.on]; less
  /// movement by all the app draws (`LessMovement`, round the whole app) and by
  /// Flutter's own animations ([ChosenMovement]).
  PhoneSettingsStoreProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'phoneSettingsProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$phoneSettingsStoreHash();

  @$internal
  @override
  PhoneSettingsStore create() => PhoneSettingsStore();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(PhoneSettings value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<PhoneSettings>(value),
    );
  }
}

String _$phoneSettingsStoreHash() =>
    r'e2a34035f0e18019231060004e55b9dade25ae0a';

/// This phone's settings. Vibration is obeyed at one place, [Haptics.on]; less
/// movement by all the app draws (`LessMovement`, round the whole app) and by
/// Flutter's own animations ([ChosenMovement]).

abstract class _$PhoneSettingsStore extends $Notifier<PhoneSettings> {
  PhoneSettings build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<PhoneSettings, PhoneSettings>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<PhoneSettings, PhoneSettings>,
              PhoneSettings,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
