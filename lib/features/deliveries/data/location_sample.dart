/// One position of the phone during a delivery attempt (FLOW_2 §9a). [recordedAt] is when the phone took it; the server
/// ignores a point it already has for that time, so a batch can be sent again safely.
class LocationSample {
  const LocationSample({required this.latitude, required this.longitude, required this.recordedAt, this.accuracyMeters});

  final double latitude;
  final double longitude;
  final double? accuracyMeters;
  final DateTime recordedAt;

  factory LocationSample.fromJson(Map<String, dynamic> json) => LocationSample(
        latitude: (json['latitude'] as num?)?.toDouble() ?? 0,
        longitude: (json['longitude'] as num?)?.toDouble() ?? 0,
        accuracyMeters: (json['accuracyMeters'] as num?)?.toDouble(),
        recordedAt: DateTime.tryParse(json['recordedAt'] as String? ?? '')?.toUtc() ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      );

  Map<String, dynamic> toJson() => {
        'latitude': latitude,
        'longitude': longitude,
        'accuracyMeters': accuracyMeters,
        'recordedAt': recordedAt.toUtc().toIso8601String(),
      };
}

/// Points waiting to be sent, oldest first. When the phone stays offline for long, the oldest are dropped beyond
/// [capacity] so memory stays small; the newest positions matter most to whoever watches the map.
class LocationBuffer {
  LocationBuffer({this.capacity = 500});

  final int capacity;
  final List<LocationSample> _points = [];

  int get length => _points.length;

  bool get isEmpty => _points.isEmpty;

  void add(LocationSample point) {
    _points.add(point);
    if (_points.length > capacity) _points.removeRange(0, _points.length - capacity);
  }

  /// The oldest [max] points, left in the buffer until [drop] confirms they were sent.
  List<LocationSample> peek(int max) => List.unmodifiable(_points.take(max));

  void drop(int count) => _points.removeRange(0, count.clamp(0, _points.length));

  void clear() => _points.clear();
}
