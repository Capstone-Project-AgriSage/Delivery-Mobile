import 'package:delivery_mobile/core/network/app_exception.dart';
import 'package:delivery_mobile/core/network/dio_provider.dart';
import 'package:delivery_mobile/features/deliveries/data/delivery_detail_models.dart';
import 'package:delivery_mobile/features/deliveries/data/delivery_repository.dart';
import 'package:delivery_mobile/features/deliveries/data/location_sample.dart';
import 'package:delivery_mobile/features/deliveries/data/position_source.dart';
import 'package:delivery_mobile/features/deliveries/providers/location_tracker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/delivery_detail_fixtures.dart';
import '../../support/delivery_fixtures.dart';
import '../../support/location_fakes.dart';
import '../../support/session_fakes.dart';

LocationSample at(int second, {double latitude = 10.04}) => LocationSample(
    latitude: latitude, longitude: 105.74, accuracyMeters: 9, recordedAt: DateTime.utc(2026, 11, 27, 3, 10, second));

Delivery running({String by = 'u-1'}) => detailOf(attempts: [attemptOf(status: AttemptStatus.inProgress, by: by)]);

void main() {
  late FakeDeliveryRepository repo;
  late FakePositionSource gps;
  late ProviderContainer container;
  late TestUserId user;

  LocationTracker tracker() => container.read(locationTrackerProvider.notifier);
  TrackingState state() => container.read(locationTrackerProvider);

  ProviderContainer build({FakePositionSource? source}) {
    gps = source ?? FakePositionSource();
    user = TestUserId('u-1');
    final c = ProviderContainer(overrides: [
      deliveryRepositoryProvider.overrideWithValue(repo),
      positionSourceProvider.overrideWithValue(gps),
      sessionUserIdProvider.overrideWith(() => user),
      // The timer never fires in a test: sending is driven by hand.
      locationTrackerProvider.overrideWith(() => LocationTracker(flushInterval: const Duration(hours: 1))),
    ]);
    addTearDown(c.dispose);
    return c;
  }

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    repo = FakeDeliveryRepository();
    container = build();
  });

  test("shares only while the running attempt is the signed-in driver's own", () async {
    await tracker().follow(running(by: 'u-2'));
    expect(state().attemptId, isNull);
    expect(gps.watches, 0);

    await tracker().follow(running());
    expect(state().isSharing, isTrue);
    expect((state().deliveryId, state().attemptId), ('d-1', 'att-1'));
    expect(gps.watches, 1);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString(LocationTracker.attemptKey), 'att-1');

    // The same attempt again (every reload of the screen) does not open a second stream.
    await tracker().follow(running());
    expect(gps.watches, 1);
  });

  test('sends the positions in batches and keeps them after a network error', () async {
    await tracker().follow(running());
    gps.controller
      ..add(at(1))
      ..add(at(2))
      ..add(at(3));
    await pumpEventQueue();
    expect(state().pending, 3);

    await tracker().flushNow();
    expect(repo.sentLocations.single.points.map((p) => p.recordedAt.second), [1, 2, 3]);
    expect((repo.sentLocations.single.id, repo.sentLocations.single.attemptId), ('d-1', 'att-1'));
    expect(state().pending, 0);
    expect(state().lastSentAt, isNotNull);

    repo.locationsError = const AppException.offline();
    gps.controller
      ..add(at(4))
      ..add(at(5));
    await pumpEventQueue();
    await tracker().flushNow();
    expect(repo.sentLocations, hasLength(1));
    expect(state().pending, 2);
    expect(state().isSharing, isTrue);

    repo.locationsError = null;
    await tracker().flushNow();
    expect(repo.sentLocations.last.points.map((p) => p.recordedAt.second), [4, 5]);
    expect(state().pending, 0);
  });

  test('sends at once when 10 positions wait', () async {
    await tracker().follow(running());
    for (var second = 0; second < LocationTracker.batchSize; second++) {
      gps.controller.add(at(second));
    }
    await pumpEventQueue();

    expect(repo.sentLocations.single.points, hasLength(LocationTracker.batchSize));
  });

  test('stops when the server says the attempt has ended', () async {
    await tracker().follow(running());
    repo.locationsError = const AppException(kind: AppErrorKind.businessRule, message: 'Đã kết thúc.', statusCode: 422);
    gps.controller.add(at(1));
    await pumpEventQueue();
    await tracker().flushNow();

    expect(state().attemptId, isNull);
    expect(state().pending, 0);
    expect(gps.controller.hasListener, isFalse);
    expect((await SharedPreferences.getInstance()).getString(LocationTracker.attemptKey), isNull);
  });

  test('a 409 means the points are already stored', () async {
    await tracker().follow(running());
    repo.locationsError = const AppException(kind: AppErrorKind.conflict, message: 'Trùng.', statusCode: 409);
    gps.controller.add(at(1));
    await pumpEventQueue();
    await tracker().flushNow();

    expect(state().pending, 0);
    expect(state().isSharing, isTrue);
  });

  test('stops once the delivery shown has no running attempt any more', () async {
    await tracker().follow(running());
    await tracker().follow(detailOf(attempts: [attemptOf(by: 'u-1')]));

    expect(state().attemptId, isNull);
    expect(gps.controller.hasListener, isFalse);
  });

  test('without permission it never watches, and asks only when the driver allows it', () async {
    container = build(source: FakePositionSource(access: LocationAccess.denied, afterRequest: LocationAccess.granted));
    await tracker().follow(running());

    expect(state().access, LocationAccess.denied);
    expect(state().isSharing, isFalse);
    expect((gps.requests, gps.watches), (0, 0));

    await tracker().allow();
    expect(gps.requests, 1);
    expect(state().isSharing, isTrue);
    expect(gps.watches, 1);
  });

  test('a permission refused for good or a switched-off GPS opens the phone settings', () async {
    container = build(source: FakePositionSource(access: LocationAccess.deniedForever));
    await tracker().follow(running());
    await tracker().allow();
    expect(gps.opened, [LocationAccess.deniedForever]);
    expect(gps.requests, 0);

    container = build(source: FakePositionSource(access: LocationAccess.serviceOff));
    await tracker().follow(running());
    await tracker().allow();
    expect(gps.opened, [LocationAccess.serviceOff]);
  });

  test('after a restart it shares again only if the saved attempt still runs', () async {
    SharedPreferences.setMockInitialValues({LocationTracker.deliveryKey: 'd-1', LocationTracker.attemptKey: 'att-1'});
    repo.details['d-1'] = running();
    await tracker().resume();
    expect(state().isSharing, isTrue);

    await tracker().stop(send: false);
    SharedPreferences.setMockInitialValues({LocationTracker.deliveryKey: 'd-1', LocationTracker.attemptKey: 'att-1'});
    repo.details['d-1'] = detailOf(attempts: [attemptOf(by: 'u-1')]);
    await tracker().resume();
    expect(state().attemptId, isNull);
    expect((await SharedPreferences.getInstance()).getString(LocationTracker.attemptKey), isNull);
  });

  test('a trip saved before the app closed shares again once the session is read', () async {
    SharedPreferences.setMockInitialValues({LocationTracker.deliveryKey: 'd-1', LocationTracker.attemptKey: 'att-1'});
    repo.details['d-1'] = running();
    tracker(); // the tracker exists before the session is known, as on a cold start
    user.set(null);
    await pumpEventQueue();
    expect(state().attemptId, isNull);

    user.set('u-1');
    await pumpEventQueue();
    expect(state().isSharing, isTrue);
  });

  test('signing out stops sharing', () async {
    await tracker().follow(running());
    user.set(null);
    await pumpEventQueue();

    expect(state().attemptId, isNull);
    expect(gps.controller.hasListener, isFalse);
  });

  test('standing still indoors (GPS quiet) sends the recent last known position', () async {
    await tracker().follow(running());
    final now = DateTime.now().toUtc();
    gps.lastKnownSample = LocationSample(latitude: 10.03, longitude: 105.77, accuracyMeters: 12, recordedAt: now.subtract(const Duration(seconds: 5)));

    await tracker().tick();
    expect(repo.sentLocations.single.points.single.accuracyMeters, 12);

    // The same last known position is not sent twice.
    await tracker().tick();
    expect(repo.sentLocations, hasLength(1));
  });

  test('a last known position that is old, or a GPS that is not quiet, adds nothing', () async {
    await tracker().follow(running());
    final now = DateTime.now().toUtc();
    gps.lastKnownSample = LocationSample(latitude: 10.03, longitude: 105.77, recordedAt: now.subtract(const Duration(minutes: 5)));
    await tracker().tick();
    expect(repo.sentLocations, isEmpty, reason: 'older than 2 minutes');

    gps.controller.add(LocationSample(latitude: 10.04, longitude: 105.74, recordedAt: now.subtract(const Duration(seconds: 10))));
    await pumpEventQueue();
    gps.lastKnownSample = LocationSample(latitude: 10.03, longitude: 105.77, recordedAt: now);
    await tracker().tick();
    expect(repo.sentLocations.single.points.single.latitude, 10.04, reason: 'the GPS spoke 10 s ago: only its point is sent');
  });

  test('the buffer keeps the newest 500 positions', () {
    final buffer = LocationBuffer();
    for (var i = 0; i < 520; i++) {
      buffer.add(LocationSample(latitude: i.toDouble(), longitude: 0, recordedAt: DateTime.utc(2026)));
    }
    expect(buffer.length, 500);
    expect(buffer.peek(1).single.latitude, 20);
    buffer.drop(499);
    expect(buffer.peek(5).single.latitude, 519);
  });

  test('a position is sent as the API expects', () {
    expect(at(20).toJson(), {
      'latitude': 10.04,
      'longitude': 105.74,
      'accuracyMeters': 9.0,
      'recordedAt': '2026-11-27T03:10:20.000Z',
    });
  });
}
