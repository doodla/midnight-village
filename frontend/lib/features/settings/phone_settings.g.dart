// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'phone_settings.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// This phone's settings. Each is obeyed at one place: [Haptics.on], and
/// `LessMovement` round the whole app.

@ProviderFor(PhoneSettingsStore)
final phoneSettingsProvider = PhoneSettingsStoreProvider._();

/// This phone's settings. Each is obeyed at one place: [Haptics.on], and
/// `LessMovement` round the whole app.
final class PhoneSettingsStoreProvider
    extends $NotifierProvider<PhoneSettingsStore, PhoneSettings> {
  /// This phone's settings. Each is obeyed at one place: [Haptics.on], and
  /// `LessMovement` round the whole app.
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
    r'88aee635d19758f2b9bed1ca77b249c35b136c5a';

/// This phone's settings. Each is obeyed at one place: [Haptics.on], and
/// `LessMovement` round the whole app.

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
