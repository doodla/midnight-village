import 'field_beacon.dart';
import 'field_delivery.dart';

/// The installed app has no web recorder.
FieldDelivery deliveryFor(String url) => throw UnsupportedError('Web only');
void watchField(FieldBeacon beacon, FieldDelivery delivery) {}
