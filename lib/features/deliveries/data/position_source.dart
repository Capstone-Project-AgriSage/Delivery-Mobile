import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';

import 'location_sample.dart';

/// Whether the app may read the phone's position.
enum LocationAccess { granted, denied, deniedForever, serviceOff }

/// The phone's position, behind an interface so tests never touch the GPS.
abstract class PositionSource {
  /// Checks the permission; with [request] it also asks when it has not been refused for good. Only an action of the
  /// driver may ask: the permission dialog pauses and resumes the app, and the app checks again on every resume.
  Future<LocationAccess> ensureAccess({bool request = false});

  /// Positions while the attempt runs, also with the screen off (Android foreground service with a notification).
  Stream<LocationSample> watch();

  /// The phone's last known position (often from Wi-Fi), or null. Used when the GPS stream stays quiet: standing still
  /// indoors Android keeps the high-accuracy stream waiting for satellites it cannot see.
  Future<LocationSample?> lastKnown();

  /// Opens the phone settings that fix [access] (the app's permissions, or the location switch).
  Future<void> openSettings(LocationAccess access);
}

class GeolocatorPositionSource implements PositionSource {
  // A point every 20 s, also while the driver stands still (at a customer's gate, in traffic): a distance filter would
  // make Android hold every update until the phone has moved that far, and the map would wrongly say the signal is
  // lost. 3 points a minute is enough for a map and light on the battery.
  static const _distanceFilterMeters = 0;
  static const _interval = Duration(seconds: 20);

  @override
  Future<LocationAccess> ensureAccess({bool request = false}) async {
    if (!await Geolocator.isLocationServiceEnabled()) return LocationAccess.serviceOff;
    var permission = await Geolocator.checkPermission();
    if (request && permission == LocationPermission.denied) permission = await Geolocator.requestPermission();
    return switch (permission) {
      LocationPermission.always || LocationPermission.whileInUse => LocationAccess.granted,
      LocationPermission.deniedForever => LocationAccess.deniedForever,
      _ => LocationAccess.denied,
    };
  }

  @override
  Stream<LocationSample> watch() => Geolocator.getPositionStream(
        locationSettings: AndroidSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: _distanceFilterMeters,
          intervalDuration: _interval,
          foregroundNotificationConfig: const ForegroundNotificationConfig(
            notificationTitle: 'Đang chia sẻ vị trí giao hàng',
            notificationText: 'Cửa hàng và khách thấy bạn trên bản đồ cho đến khi kết thúc lượt giao.',
            notificationChannelName: 'Vị trí giao hàng',
            enableWakeLock: true,
            setOngoing: true,
          ),
        ),
      ).map(_sample);

  @override
  Future<LocationSample?> lastKnown() async {
    final position = await Geolocator.getLastKnownPosition();
    return position == null ? null : _sample(position);
  }

  static LocationSample _sample(Position position) => LocationSample(
        latitude: position.latitude,
        longitude: position.longitude,
        accuracyMeters: position.accuracy.isFinite && position.accuracy >= 0 ? position.accuracy : null,
        recordedAt: position.timestamp,
      );

  @override
  Future<void> openSettings(LocationAccess access) async {
    if (access == LocationAccess.serviceOff) {
      await Geolocator.openLocationSettings();
    } else {
      await Geolocator.openAppSettings();
    }
  }
}

final positionSourceProvider = Provider<PositionSource>((ref) => GeolocatorPositionSource());
