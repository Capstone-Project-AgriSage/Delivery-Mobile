import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/network/app_exception.dart';
import '../../../core/network/dio_provider.dart';
import '../data/delivery_detail_models.dart';
import '../data/delivery_repository.dart';
import '../data/location_sample.dart';
import '../data/position_source.dart';

/// What the driver's phone is sharing right now. [attemptId] is null when nothing is shared.
class TrackingState {
  const TrackingState({this.deliveryId, this.attemptId, this.access, this.pending = 0, this.lastSentAt});

  final String? deliveryId;
  final String? attemptId;

  /// Null until the permission has been checked for this attempt.
  final LocationAccess? access;

  /// Points taken but not sent yet (offline, or waiting for the next round).
  final int pending;
  final DateTime? lastSentAt;

  bool get isSharing => attemptId != null && access == LocationAccess.granted;

  TrackingState copyWith({int? pending, DateTime? lastSentAt}) => TrackingState(
        deliveryId: deliveryId,
        attemptId: attemptId,
        access: access,
        pending: pending ?? this.pending,
        lastSentAt: lastSentAt ?? this.lastSentAt,
      );
}

/// Shares the phone's position while the driver's own attempt runs (FLOW_2 §9a), also with the screen off. Points are
/// sent in batches every [flushInterval] or as soon as [batchSize] wait; after a network error they are kept (at most
/// 500) and sent with the next batch. Sharing never blocks the delivery: without permission the driver still delivers,
/// and the screen only says the store and the customer cannot see them.
class LocationTracker extends Notifier<TrackingState> {
  LocationTracker({this.flushInterval = const Duration(seconds: 20)});

  final Duration flushInterval;

  static const batchSize = 10;
  static const maxPerRequest = 100;
  static const deliveryKey = 'tracking.deliveryId';
  static const attemptKey = 'tracking.attemptId';

  final _buffer = LocationBuffer(capacity: 500);
  StreamSubscription<LocationSample>? _positions;
  Timer? _timer;
  Future<void>? _sending;
  String? _starting;

  @override
  TrackingState build() {
    // Signing out ends the sharing of this phone.
    ref.listen<String?>(sessionUserIdProvider, (previous, next) {
      if (next == null && state.attemptId != null) unawaited(stop(send: false));
    });
    ref.onDispose(_cancel);
    return const TrackingState();
  }

  /// Called with every delivery the detail screen shows: shares while the running attempt is the signed-in driver's,
  /// and stops once this delivery has no running attempt any more.
  Future<void> follow(Delivery delivery) async {
    final attempt = delivery.activeAttempt;
    final userId = ref.read(sessionUserIdProvider);
    if (attempt != null && userId != null && attempt.attemptedByUserId == userId) {
      await start(delivery.id, attempt.id);
    } else if (state.deliveryId == delivery.id) {
      // The attempt has ended: the server would refuse what is left.
      await stop(send: false);
    }
  }

  /// [askPermission] only for an action of the driver (starting the trip, the "allow" button).
  Future<void> start(String deliveryId, String attemptId, {bool askPermission = false}) async {
    if (_starting == attemptId || (state.attemptId == attemptId && _positions != null)) return;
    _starting = attemptId;
    try {
      if (state.attemptId != null && state.attemptId != attemptId) await stop();
      final source = ref.read(positionSourceProvider);
      final LocationAccess access;
      try {
        access = await source.ensureAccess(request: askPermission);
      } catch (_) {
        // No location service on this device: delivering goes on without the map.
        return;
      }
      state = TrackingState(deliveryId: deliveryId, attemptId: attemptId, access: access);
      await _remember(deliveryId, attemptId);
      if (access != LocationAccess.granted) return;

      _positions = source.watch().listen(_onPosition, onError: (Object _) {});
      _timer = Timer.periodic(flushInterval, (_) => unawaited(flushNow()));
    } finally {
      _starting = null;
    }
  }

  /// After the app was closed during a trip: shares again if the saved attempt is still running.
  Future<void> resume() async {
    try {
      if (ref.read(sessionUserIdProvider) == null || _positions != null || _starting != null) return;
      final prefs = await SharedPreferences.getInstance();
      final deliveryId = prefs.getString(deliveryKey);
      final attemptId = prefs.getString(attemptKey);
      if (deliveryId == null || attemptId == null) return;

      final Delivery delivery;
      try {
        delivery = await ref.read(deliveryRepositoryProvider).detail(deliveryId);
      } on AppException catch (error) {
        if (error.statusCode == 404 || error.statusCode == 403) await _forget();
        return;
      }
      if (delivery.activeAttempt?.id == attemptId) {
        await follow(delivery);
      } else {
        await _forget();
      }
    } catch (_) {
      // Never break the app over location sharing.
    }
  }

  /// Sends what is waiting now (before completing an attempt, so the last points are not refused afterwards).
  Future<void> flushNow() => _sending ??= _send().whenComplete(() => _sending = null);

  /// Stops sharing. [send] first sends what is waiting (the attempt still runs).
  Future<void> stop({bool send = true}) async {
    if (send) await flushNow();
    _cancel();
    _buffer.clear();
    state = const TrackingState();
    await _forget();
  }

  /// The driver's "allow" button: asks again while Android still may, otherwise opens the phone settings (the app
  /// checks again when the driver comes back).
  Future<void> allow() async {
    final access = state.access;
    final deliveryId = state.deliveryId;
    final attemptId = state.attemptId;
    if (access == null || access == LocationAccess.granted || deliveryId == null || attemptId == null) return;
    if (access == LocationAccess.denied) {
      await start(deliveryId, attemptId, askPermission: true);
      if (state.access != LocationAccess.deniedForever) return;
    }
    await ref.read(positionSourceProvider).openSettings(state.access ?? access);
  }

  void _onPosition(LocationSample sample) {
    _buffer.add(sample);
    state = state.copyWith(pending: _buffer.length);
    if (_buffer.length >= batchSize) unawaited(flushNow());
  }

  Future<void> _send() async {
    final deliveryId = state.deliveryId;
    final attemptId = state.attemptId;
    if (deliveryId == null || attemptId == null) return;

    while (!_buffer.isEmpty) {
      final batch = _buffer.peek(maxPerRequest);
      try {
        await ref.read(deliveryRepositoryProvider).sendLocations(deliveryId, attemptId, batch);
        _buffer.drop(batch.length);
      } on AppException catch (error) {
        switch (error.statusCode) {
          case 409 || 400:
            // 409: the same points arrived twice at once (already stored). 400: points the server will never take.
            _buffer.drop(batch.length);
          case 422 || 404 || 403:
            // The attempt has ended, or it is not this driver's any more.
            await stop(send: false);
            return;
          default:
            // Offline, slow network, server error, expired session: keep the points for the next round.
            state = state.copyWith(pending: _buffer.length);
            return;
        }
      }
      if (state.attemptId != attemptId) return;
      state = state.copyWith(pending: _buffer.length, lastSentAt: DateTime.now());
    }
  }

  void _cancel() {
    unawaited(_positions?.cancel());
    _positions = null;
    _timer?.cancel();
    _timer = null;
  }

  Future<void> _remember(String deliveryId, String attemptId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(deliveryKey, deliveryId);
      await prefs.setString(attemptKey, attemptId);
    } catch (_) {
      // Only used to share again after a restart.
    }
  }

  Future<void> _forget() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(deliveryKey);
      await prefs.remove(attemptKey);
    } catch (_) {}
  }
}

final locationTrackerProvider = NotifierProvider<LocationTracker, TrackingState>(LocationTracker.new);
