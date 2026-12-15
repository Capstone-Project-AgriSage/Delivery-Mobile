import 'dart:async';

import 'package:delivery_mobile/features/deliveries/data/location_sample.dart';
import 'package:delivery_mobile/features/deliveries/data/position_source.dart';

/// A GPS that a test drives by hand.
class FakePositionSource implements PositionSource {
  FakePositionSource({this.access = LocationAccess.granted, this.afterRequest});

  LocationAccess access;

  /// What the driver answers to the permission dialog (null: the dialog changes nothing).
  final LocationAccess? afterRequest;
  int requests = 0;
  int watches = 0;
  final opened = <LocationAccess>[];
  final controller = StreamController<LocationSample>.broadcast();

  /// What `lastKnown()` answers.
  LocationSample? lastKnownSample;

  @override
  Future<LocationSample?> lastKnown() async => lastKnownSample;

  @override
  Future<LocationAccess> ensureAccess({bool request = false}) async {
    if (request && access == LocationAccess.denied) {
      requests++;
      access = afterRequest ?? access;
    }
    return access;
  }

  @override
  Stream<LocationSample> watch() {
    watches++;
    return controller.stream;
  }

  @override
  Future<void> openSettings(LocationAccess access) async => opened.add(access);
}
