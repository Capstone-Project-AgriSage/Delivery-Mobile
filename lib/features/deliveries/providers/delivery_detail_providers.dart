import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/network/app_exception.dart';
import '../../../core/network/dio_provider.dart';
import '../data/delivery_attempt_logic.dart';
import '../data/delivery_detail_models.dart';
import '../data/delivery_repository.dart';
import 'delivery_providers.dart';
import 'location_tracker.dart';

/// Everything the detail screen shows. Only the delivery itself is required: if the incidents cannot be read the screen
/// still opens and says so where they would be.
class DeliveryDetail {
  const DeliveryDetail({required this.delivery, required this.incidents, this.incidentsFailed = false});

  final Delivery delivery;
  final List<DeliveryIncident> incidents;
  final bool incidentsFailed;
}

/// One delivery of the signed-in driver. The server answers 404 for a delivery that is not theirs.
class DeliveryDetailController extends AutoDisposeFamilyAsyncNotifier<DeliveryDetail, String> {
  @override
  Future<DeliveryDetail> build(String arg) async {
    ref.watch(sessionUserIdProvider);
    final repo = ref.watch(deliveryRepositoryProvider);

    // Both at once. A failure of the incidents becomes `null` here, so it never escapes unobserved.
    final incidentsRequest = repo.incidents(arg).then<List<DeliveryIncident>?>((list) => list, onError: (_) => null);
    final delivery = await repo.detail(arg);
    final incidents = await incidentsRequest;
    _followLocation(delivery);
    return DeliveryDetail(delivery: delivery, incidents: incidents ?? const [], incidentsFailed: incidents == null);
  }

  /// Shows the delivery the server has just answered with (every action on a delivery answers with the full delivery).
  void replace(Delivery delivery) {
    final current = state.valueOrNull;
    state = AsyncData(
      DeliveryDetail(
        delivery: delivery,
        incidents: current?.incidents ?? const [],
        incidentsFailed: current?.incidentsFailed ?? false,
      ),
    );
    _followLocation(delivery);
    _refreshOverviews();
  }

  /// Reads the delivery and its incidents again (after somebody else changed the delivery, or a failed action).
  Future<void> reload() async {
    ref.invalidateSelf();
    try {
      await future;
    } on AppException {
      // The screen shows its own error.
    }
  }

  /// "Bắt đầu giao": starts an attempt that carries everything still to be delivered. The server answers with the
  /// attempt only, so the delivery is read again to show the running attempt.
  Future<void> startAttempt() async {
    final attempt = await ref.read(deliveryRepositoryProvider).startAttempt(arg);
    // The driver's own action: the one moment the app asks for the location permission. Not waited for: sharing the
    // position never holds up or stops a delivery.
    unawaited(ref.read(locationTrackerProvider.notifier).start(arg, attempt.id, askPermission: true).catchError((Object _) {}));
    await reload();
    _refreshOverviews();
  }

  /// Ends the running attempt and shows the delivery as the server answers it (delivered, partly delivered, or back to
  /// waiting for the store).
  Future<Delivery> completeAttempt(String attemptId, CompleteAttemptRequest request) async {
    // The last positions go first: once the attempt has ended the server refuses them.
    await ref.read(locationTrackerProvider.notifier).flushNow();
    final updated = await ref.read(deliveryRepositoryProvider).completeAttempt(arg, attemptId, request);
    replace(updated);
    return updated;
  }

  /// Reports an incident and reads the delivery again so the list of incidents shows it.
  Future<void> reportIncident(CreateIncidentRequest request) async {
    await ref.read(deliveryRepositoryProvider).reportIncident(arg, request);
    await reload();
  }

  /// Shares the phone's position while this delivery's running attempt is the driver's own (FLOW_2 §9a); stops when
  /// it has ended. Never waited for and never fails the screen.
  void _followLocation(Delivery delivery) => unawaited(ref.read(locationTrackerProvider.notifier).follow(delivery));

  /// The lists and the counts read the same deliveries: have them ask again the next time they are shown. Only those
  /// somebody has opened are refreshed; invalidating an unread provider would start it for nothing.
  void _refreshOverviews() {
    if (ref.exists(deliveryCountsProvider)) ref.invalidate(deliveryCountsProvider);
    ref.invalidate(deliveryListProvider);
  }
}

final deliveryDetailProvider = AsyncNotifierProvider.autoDispose
    .family<DeliveryDetailController, DeliveryDetail, String>(DeliveryDetailController.new);

/// Opens a link in another app (the phone dialler, a map). Replaceable in tests. False when nothing could open it.
typedef UrlOpener = Future<bool> Function(Uri uri);

final urlOpenerProvider = Provider<UrlOpener>((ref) {
  return (uri) async {
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  };
});
