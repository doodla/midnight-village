// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'vibration.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

@ProviderFor(phoneVibrates)
final phoneVibratesProvider = PhoneVibratesProvider._();

final class PhoneVibratesProvider extends $FunctionalProvider<bool, bool, bool>
    with $Provider<bool> {
  PhoneVibratesProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'phoneVibratesProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$phoneVibratesHash();

  @$internal
  @override
  $ProviderElement<bool> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  bool create(Ref ref) {
    return phoneVibrates(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(bool value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<bool>(value),
    );
  }
}

String _$phoneVibratesHash() => r'893e853edea08d778a26af929dc91ef114fe1f94';
