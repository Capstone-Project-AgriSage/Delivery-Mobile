import '../../../core/utils/json_utils.dart';

/// The delivery statuses the server reports (FLOW_2 §35.5). Kept as text: a status the app does not know yet still
/// shows (as its own code) instead of breaking a screen.
abstract final class DeliveryStatus {
  static const draft = 'DRAFT';
  static const assigned = 'ASSIGNED';
  static const outForDelivery = 'OUT_FOR_DELIVERY';
  static const partiallyDelivered = 'PARTIALLY_DELIVERED';
  static const retryPending = 'RETRY_PENDING';
  static const delivered = 'DELIVERED';
  static const cancelled = 'CANCELLED';

  /// Nothing more for the driver to do with it.
  static bool isClosed(String status) => status == delivered || status == cancelled;
}

class AssignedStaff {
  const AssignedStaff({required this.userId, required this.fullName, this.phoneNumber});

  final String userId;
  final String fullName;
  final String? phoneNumber;

  factory AssignedStaff.fromJson(Map<String, dynamic> json) => AssignedStaff(
        userId: asString(json['userId']),
        fullName: asString(json['fullName']),
        phoneNumber: asStringOrNull(json['phoneNumber']),
      );
}

/// One row of `GET /api/deliveries` (the server already limits it to the signed-in driver).
class DeliveryListItem {
  const DeliveryListItem({
    required this.id,
    required this.deliveryNumber,
    required this.orderId,
    required this.orderNumber,
    required this.status,
    required this.itemCount,
    this.assignedTo,
    this.recipientName,
    this.province,
    this.scheduledAt,
    this.dispatchedAt,
    this.completedAt,
    this.createdAt,
  });

  final String id;
  final String deliveryNumber;
  final String orderId;
  final String orderNumber;
  final String status;
  final int itemCount;
  final AssignedStaff? assignedTo;
  final String? recipientName;
  final String? province;
  final DateTime? scheduledAt;
  final DateTime? dispatchedAt;
  final DateTime? completedAt;
  final DateTime? createdAt;

  factory DeliveryListItem.fromJson(Map<String, dynamic> json) {
    final staff = json['assignedTo'];
    return DeliveryListItem(
      id: asString(json['id']),
      deliveryNumber: asString(json['deliveryNumber']),
      orderId: asString(json['orderId']),
      orderNumber: asString(json['orderNumber']),
      status: asString(json['status']),
      itemCount: asInt(json['itemCount']),
      assignedTo: staff is Map<String, dynamic> ? AssignedStaff.fromJson(staff) : null,
      recipientName: asStringOrNull(json['recipientName']),
      province: asStringOrNull(json['province']),
      scheduledAt: asDateTime(json['scheduledAt']),
      dispatchedAt: asDateTime(json['dispatchedAt']),
      completedAt: asDateTime(json['completedAt']),
      createdAt: asDateTime(json['createdAt']),
    );
  }
}
