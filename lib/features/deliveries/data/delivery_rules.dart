import 'delivery_detail_models.dart';
import 'delivery_models.dart';

/// What the driver can do about a delivery right now (FE_GUIDE_FLOW_2 §D2).
enum DeliveryAction {
  /// Nothing: the trip is finished, cancelled or still a draft.
  none,

  /// The store has not sent the trip out yet (assigned, to be redelivered, partly delivered). The driver cannot start it
  /// themselves: it moves to "Cần giao" when the store presses "Xuất phát".
  waitForStore,

  /// The store sent it out and no attempt is running: "Bắt đầu giao".
  start,

  /// An attempt is running: the driver finishes it (all, part, nothing) or reports an incident.
  finish,
}

/// Pure so it can be tested without a screen.
DeliveryAction actionFor(Delivery delivery) {
  // A running attempt always comes first, whatever the status says.
  if (delivery.activeAttempt != null) return DeliveryAction.finish;

  return switch (delivery.status) {
    DeliveryStatus.outForDelivery => DeliveryAction.start,
    DeliveryStatus.assigned || DeliveryStatus.retryPending || DeliveryStatus.partiallyDelivered => DeliveryAction.waitForStore,
    _ => DeliveryAction.none,
  };
}

/// `tel:` link for the recipient's number; null when there is none. Spaces and dots are dropped, `+` is kept.
Uri? telUri(String? phone) {
  final cleaned = (phone ?? '').replaceAll(RegExp(r'[^0-9+]'), '');
  if (cleaned.isEmpty) return null;
  return Uri(scheme: 'tel', path: cleaned);
}

/// A map link: on the saved coordinates when there are some (exact), otherwise a search for the written address.
/// Null when the delivery has neither.
Uri? mapsUri(DeliveryAddress address) {
  if (address.hasCoordinates) {
    return Uri.https('www.google.com', '/maps/search/', {'api': '1', 'query': '${address.latitude},${address.longitude}'});
  }
  final text = address.fullAddress;
  if (text.isEmpty) return null;
  return Uri.https('www.google.com', '/maps/search/', {'api': '1', 'query': text});
}
