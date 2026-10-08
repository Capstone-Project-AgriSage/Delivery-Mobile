import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/dio_provider.dart';
import '../../../core/network/paged.dart';
import '../../../core/network/paged_list.dart';
import '../../../core/utils/vn_time.dart';
import '../data/delivery_models.dart';
import '../data/delivery_repository.dart';

/// What the list asks the server for: one status (the server takes only one per call) and an optional search text.
class DeliveryQuery {
  const DeliveryQuery({required this.status, this.search = ''});

  final String status;
  final String search;

  @override
  bool operator ==(Object other) => other is DeliveryQuery && other.status == status && other.search == search;

  @override
  int get hashCode => Object.hash(status, search);
}

/// The driver's deliveries for one [DeliveryQuery], loaded a page at a time. They belong to one user, so the list starts
/// again when someone else signs in.
class DeliveryListController extends PagedListNotifier<DeliveryListItem, DeliveryQuery> {
  @override
  Future<PagedListState<DeliveryListItem>> build(DeliveryQuery arg) {
    ref.watch(sessionUserIdProvider);
    return super.build(arg);
  }

  @override
  Future<Paged<DeliveryListItem>> fetchPage(DeliveryQuery arg, int page) => ref
      .read(deliveryRepositoryProvider)
      .list(status: arg.status, search: arg.search, page: page, pageSize: PagedListNotifier.pageSize);
}

final deliveryListProvider = AsyncNotifierProvider.autoDispose
    .family<DeliveryListController, PagedListState<DeliveryListItem>, DeliveryQuery>(DeliveryListController.new);

/// "Now", replaceable in tests. "Today" is always the Vietnamese date, never the phone's.
final deliveryClockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// The numbers on the overview page.
class DeliveryCounts {
  const DeliveryCounts({
    required this.outForDelivery,
    required this.assigned,
    required this.retryPending,
    required this.partiallyDelivered,
    required this.scheduledToday,
  });

  /// Trips the store has sent out: the driver can start them.
  final int outForDelivery;
  final int assigned;
  final int retryPending;
  final int partiallyDelivered;

  /// Trips with an appointment today that are not finished or cancelled.
  final int scheduledToday;

  /// Trips that wait for the store to send them out; the driver cannot start these.
  int get waitingToDispatch => assigned + retryPending + partiallyDelivered;
}

/// Counts come from pages of one row (`totalCount`), not from downloading the lists. "Delivered today" is left out on
/// purpose: the server filters dates on the appointment day, not on the day the trip was finished.
final deliveryCountsProvider = FutureProvider.autoDispose<DeliveryCounts>((ref) async {
  ref.watch(sessionUserIdProvider);
  final repo = ref.watch(deliveryRepositoryProvider);
  final today = vnDateIso(ref.read(deliveryClockProvider)());

  // All five at once; if any fails the whole overview shows one error with a retry.
  final results = await Future.wait<Object>([
    repo.count(status: DeliveryStatus.outForDelivery),
    repo.count(status: DeliveryStatus.assigned),
    repo.count(status: DeliveryStatus.retryPending),
    repo.count(status: DeliveryStatus.partiallyDelivered),
    // A driver has a handful of trips a day, so one page of 100 holds them all; delivered and cancelled ones are skipped.
    repo.list(fromDate: today, toDate: today, pageSize: 100),
  ]);

  final todayPage = results[4] as Paged<DeliveryListItem>;
  return DeliveryCounts(
    outForDelivery: results[0] as int,
    assigned: results[1] as int,
    retryPending: results[2] as int,
    partiallyDelivered: results[3] as int,
    scheduledToday: todayPage.items.where((d) => !DeliveryStatus.isClosed(d.status)).length,
  );
});
