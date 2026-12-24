import '../../../core/utils/json_utils.dart';
import 'delivery_models.dart';

abstract final class AttemptStatus {
  static const inProgress = 'IN_PROGRESS';
  static const success = 'SUCCESS';
  static const partialSuccess = 'PARTIAL_SUCCESS';
  static const failed = 'FAILED';
  static const cancelled = 'CANCELLED';
}

abstract final class IncidentStatus {
  static const open = 'OPEN';
  static const resolved = 'RESOLVED';
}

List<T> _list<T>(Object? raw, T Function(Map<String, dynamic>) parse) =>
    raw is List ? raw.whereType<Map<String, dynamic>>().map(parse).toList(growable: false) : const [];

/// Where the goods go. The coordinates, when the farmer saved them, open a map exactly on the field.
class DeliveryAddress {
  const DeliveryAddress({
    this.recipientName,
    this.recipientPhone,
    this.addressLine,
    this.ward,
    this.district,
    this.province,
    this.latitude,
    this.longitude,
  });

  final String? recipientName;
  final String? recipientPhone;
  final String? addressLine;
  final String? ward;
  final String? district;
  final String? province;
  final double? latitude;
  final double? longitude;

  /// `Ấp 2, Xã Thới Đông, Thới Lai, Cần Thơ`: the parts that are filled in, in reading order.
  String get fullAddress =>
      [addressLine, ward, district, province].where((p) => p != null && p.trim().isNotEmpty).join(', ');

  bool get hasCoordinates => latitude != null && longitude != null;

  factory DeliveryAddress.fromJson(Map<String, dynamic> json) => DeliveryAddress(
        recipientName: asStringOrNull(json['recipientName']),
        recipientPhone: asStringOrNull(json['recipientPhone']),
        addressLine: asStringOrNull(json['addressLine']),
        ward: asStringOrNull(json['ward']),
        district: asStringOrNull(json['district']),
        province: asStringOrNull(json['province']),
        latitude: asDoubleOrNull(json['latitude']),
        longitude: asDoubleOrNull(json['longitude']),
      );
}

/// A lot the goods of one line come from. A lot the store swapped out (`RELEASED`) stays in the list as history.
class DeliveryAllocation {
  const DeliveryAllocation({
    required this.id,
    required this.inventoryLotId,
    required this.allocatedBaseQuantity,
    required this.deliveredBaseQuantity,
    required this.releasedBaseQuantity,
    required this.status,
    this.lotNumber,
    this.expiryDate,
  });

  static const released = 'RELEASED';

  final String id;
  final String inventoryLotId;
  final String? lotNumber;
  final DateTime? expiryDate;
  final int allocatedBaseQuantity;
  final int deliveredBaseQuantity;
  final int releasedBaseQuantity;
  final String status;

  bool get isReleased => status == released;

  /// What of this lot is still to be delivered on this trip.
  int get openBaseQuantity {
    final open = allocatedBaseQuantity - deliveredBaseQuantity - releasedBaseQuantity;
    return open < 0 ? 0 : open;
  }

  factory DeliveryAllocation.fromJson(Map<String, dynamic> json) => DeliveryAllocation(
        id: asString(json['id']),
        inventoryLotId: asString(json['inventoryLotId']),
        lotNumber: asStringOrNull(json['lotNumber']),
        expiryDate: asDateTime(json['expiryDate']),
        allocatedBaseQuantity: asInt(json['allocatedBaseQuantity']),
        deliveredBaseQuantity: asInt(json['deliveredBaseQuantity']),
        releasedBaseQuantity: asInt(json['releasedBaseQuantity']),
        status: asString(json['status']),
      );
}

/// One product line of a delivery. Quantities named `...BaseQuantity` are in the smallest unit (e.g. packs); the line
/// is sold in [packagingName] (e.g. a box of 10 packs), [conversionToBase] base units each.
class DeliveryLine {
  const DeliveryLine({
    required this.id,
    required this.orderItemId,
    required this.productName,
    required this.packagingName,
    required this.plannedQuantity,
    required this.plannedBaseQuantity,
    required this.deliveredBaseQuantity,
    required this.remainingBaseQuantity,
    required this.status,
    required this.allocations,
    this.sku,
    this.unitPrice,
  });

  final String id;
  final String orderItemId;
  final String? sku;
  final String productName;
  final String packagingName;

  /// Price of one [packagingName] on the order; null from a server that does not send it yet.
  final double? unitPrice;
  final int plannedQuantity;
  final int plannedBaseQuantity;
  final int deliveredBaseQuantity;
  final int remainingBaseQuantity;
  final String status;
  final List<DeliveryAllocation> allocations;

  /// Base units in one [packagingName]; 1 when the line has no quantity yet.
  int get conversionToBase => plannedQuantity > 0 ? (plannedBaseQuantity / plannedQuantity).round() : 1;

  /// What is left to deliver, counted in [packagingName].
  int get remainingQuantity => (remainingBaseQuantity / conversionToBase).round();

  /// The lots in use now (the swapped-out ones are history).
  List<DeliveryAllocation> get activeAllocations => allocations.where((a) => !a.isReleased).toList(growable: false);

  factory DeliveryLine.fromJson(Map<String, dynamic> json) => DeliveryLine(
        id: asString(json['id']),
        orderItemId: asString(json['orderItemId']),
        sku: asStringOrNull(json['sku']),
        productName: asString(json['productName']),
        packagingName: asString(json['packagingName']),
        unitPrice: asDoubleOrNull(json['unitPrice']),
        plannedQuantity: asInt(json['plannedQuantity']),
        plannedBaseQuantity: asInt(json['plannedBaseQuantity']),
        deliveredBaseQuantity: asInt(json['deliveredBaseQuantity']),
        remainingBaseQuantity: asInt(json['remainingBaseQuantity']),
        status: asString(json['status']),
        allocations: _list(json['allocations'], DeliveryAllocation.fromJson),
      );
}

/// What one lot carried on an attempt and how much of it arrived.
class DeliveryAttemptItem {
  const DeliveryAttemptItem({
    required this.allocationId,
    required this.attemptedBaseQuantity,
    required this.deliveredBaseQuantity,
    required this.failedBaseQuantity,
    this.lotNumber,
  });

  final String allocationId;
  final String? lotNumber;
  final int attemptedBaseQuantity;
  final int deliveredBaseQuantity;
  final int failedBaseQuantity;

  factory DeliveryAttemptItem.fromJson(Map<String, dynamic> json) => DeliveryAttemptItem(
        allocationId: asString(json['allocationId']),
        lotNumber: asStringOrNull(json['lotNumber']),
        attemptedBaseQuantity: asInt(json['attemptedBaseQuantity']),
        deliveredBaseQuantity: asInt(json['deliveredBaseQuantity']),
        failedBaseQuantity: asInt(json['failedBaseQuantity']),
      );
}

/// One try at handing the goods over (a delivery can take several).
class DeliveryAttempt {
  const DeliveryAttempt({
    required this.id,
    required this.attemptNumber,
    required this.status,
    required this.items,
    this.startedAt,
    this.completedAt,
    this.receiverName,
    this.proofImageUrl,
    this.failureReasonCode,
    this.note,
    this.attemptedByUserId,
  });

  final String id;
  final int attemptNumber;
  final String status;
  final DateTime? startedAt;
  final DateTime? completedAt;
  final String? receiverName;
  final String? proofImageUrl;
  final String? failureReasonCode;
  final String? note;
  final List<DeliveryAttemptItem> items;

  /// The user who started the attempt: only that driver's phone shares its position for it (FLOW_2 §9a).
  final String? attemptedByUserId;

  bool get isInProgress => status == AttemptStatus.inProgress;

  factory DeliveryAttempt.fromJson(Map<String, dynamic> json) => DeliveryAttempt(
        id: asString(json['id']),
        attemptNumber: asInt(json['attemptNumber']),
        status: asString(json['status']),
        startedAt: asDateTime(json['startedAt']),
        completedAt: asDateTime(json['completedAt']),
        receiverName: asStringOrNull(json['receiverName']),
        proofImageUrl: asStringOrNull(json['proofImageUrl']),
        failureReasonCode: asStringOrNull(json['failureReasonCode']),
        note: asStringOrNull(json['note']),
        items: _list(json['items'], DeliveryAttemptItem.fromJson),
        attemptedByUserId: json['attemptedBy'] is Map ? asStringOrNull((json['attemptedBy'] as Map)['userId']) : null,
      );
}

/// `GET /api/deliveries/{id}`: the full delivery with its lines, lots and attempts. Every action on a delivery answers
/// with this, so the screen swaps its state for the answer.
/// Cash the driver hands over with the replacement of an exchange at home (the store's refund of the difference).
class CashRefund {
  const CashRefund({required this.refundNumber, required this.amount, required this.status});

  final String refundNumber;
  final double amount;

  /// PENDING until the driver hands it over, then COMPLETED.
  final String status;

  bool get isPending => status == 'PENDING';

  static CashRefund? fromJson(Object? json) => json is Map<String, dynamic>
      ? CashRefund(refundNumber: asString(json['refundNumber']), amount: asDouble(json['amount']), status: asString(json['status']))
      : null;
}

/// The money side of a delivery (`DeliveryResponse.payment`). For a COD order, [amountToCollect] is the cash the driver
/// must collect at the door for this trip; the other figures explain where it comes from.
class DeliveryPayment {
  const DeliveryPayment({
    required this.settlementType,
    required this.orderTotal,
    required this.paidAmount,
    required this.deliveryValue,
    required this.amountToCollect,
    required this.cashCollected,
    required this.cashRemitted,
    required this.reconciliationStatus,
  });

  /// FULL_PAYMENT, CREDIT or COD.
  final String settlementType;
  final double orderTotal;

  /// Paid on the order so far (before and at the door).
  final double paidAmount;

  /// Value of the goods this trip carries.
  final double deliveryValue;

  /// Cash still to collect on this trip (0 when nothing is due).
  final double amountToCollect;

  /// Cash already collected on this trip.
  final double cashCollected;

  /// Of [cashCollected], what the driver has handed in to the store.
  final double cashRemitted;

  /// NOT_COLLECTED, PENDING_RECONCILIATION, PARTIALLY_RECONCILED or RECONCILED.
  final String reconciliationStatus;

  bool get isCod => settlementType == 'COD';

  /// The driver must collect cash before handing the goods over.
  bool get collectsCash => isCod && amountToCollect > 0;

  String get reconciliationLabel => switch (reconciliationStatus) {
        'NOT_COLLECTED' => 'Chưa thu',
        'PENDING_RECONCILIATION' => 'Đã thu, chưa nộp về cửa hàng',
        'PARTIALLY_RECONCILED' => 'Đã nộp một phần',
        'RECONCILED' => 'Đã đối soát',
        _ => reconciliationStatus,
      };

  static DeliveryPayment? fromJson(Object? json) => json is Map<String, dynamic>
      ? DeliveryPayment(
          settlementType: asString(json['settlementType']),
          orderTotal: asDouble(json['orderTotal']),
          paidAmount: asDouble(json['paidAmount']),
          deliveryValue: asDouble(json['deliveryValue']),
          amountToCollect: asDouble(json['amountToCollect']),
          cashCollected: asDouble(json['cashCollected']),
          cashRemitted: asDouble(json['cashRemitted']),
          reconciliationStatus: asStringOrNull(json['codReconciliationStatus']) ?? 'NOT_COLLECTED',
        )
      : null;
}

/// One old item the driver takes back on a one-trip exchange at home, in the packs the Farmer bought.
class ExchangeOldItem {
  const ExchangeOldItem({required this.productName, required this.packagingName, required this.quantity});

  final String productName;
  final String packagingName;
  final int quantity;

  factory ExchangeOldItem.fromJson(Map<String, dynamic> json) => ExchangeOldItem(
        productName: asString(json['productName']),
        packagingName: asString(json['packagingName']),
        quantity: asDouble(json['quantity']).round(),
      );
}

/// A store owner or sales staff member who can check the old goods on the video call.
class ExchangeDecider {
  const ExchangeDecider({required this.userId, required this.fullName, required this.role});

  final String userId;
  final String fullName;

  /// STORE_OWNER or SALES_STAFF.
  final String role;

  String get roleLabel => role == 'STORE_OWNER' ? 'Chủ cửa hàng' : 'Nhân viên bán hàng';

  factory ExchangeDecider.fromJson(Map<String, dynamic> json) =>
      ExchangeDecider(userId: asString(json['userId']), fullName: asString(json['fullName']), role: asString(json['role']));
}

/// The delivery of a one-trip exchange at home (EXCHANGES.md, 2026-12-07): the driver brings the new goods and takes the
/// old ones in the same visit, after a store staff member checked the old goods on a video call. All or nothing.
class DeliveryExchange {
  const DeliveryExchange({
    required this.exchangeId,
    required this.returnNumber,
    required this.oldItems,
    required this.cashAtDoor,
    required this.deciders,
  });

  final String exchangeId;
  final String returnNumber;
  final List<ExchangeOldItem> oldItems;

  /// Cash the driver hands the customer when the exchange is done (0 when none).
  final double cashAtDoor;
  final List<ExchangeDecider> deciders;

  static DeliveryExchange? fromJson(Object? json) => json is Map<String, dynamic>
      ? DeliveryExchange(
          exchangeId: asString(json['exchangeId']),
          returnNumber: asString(json['returnNumber']),
          oldItems: _list(json['oldItems'], ExchangeOldItem.fromJson),
          cashAtDoor: asDouble(json['cashAtDoor']),
          deciders: _list(json['deciders'], ExchangeDecider.fromJson),
        )
      : null;
}

class Delivery {
  const Delivery({
    required this.id,
    required this.deliveryNumber,
    required this.orderId,
    required this.orderNumber,
    required this.status,
    required this.address,
    required this.items,
    required this.attempts,
    this.assignedTo,
    this.scheduledAt,
    this.dispatchedAt,
    this.completedAt,
    this.note,
    this.cancelReason,
    this.cashRefund,
    this.exchange,
    this.payment,
  });

  /// How the order is paid and, for COD, the cash to collect on this trip. Null from an older server.
  final DeliveryPayment? payment;

  /// Set for the replacement of a one-trip exchange at home; null for any other delivery.
  final DeliveryExchange? exchange;

  /// Set for the replacement of an exchange at home whose difference the store refunds in cash.
  final CashRefund? cashRefund;

  final String id;
  final String deliveryNumber;
  final String orderId;
  final String orderNumber;
  final String status;
  final AssignedStaff? assignedTo;
  final DeliveryAddress address;
  final DateTime? scheduledAt;
  final DateTime? dispatchedAt;
  final DateTime? completedAt;
  final String? note;
  final String? cancelReason;
  final List<DeliveryLine> items;
  final List<DeliveryAttempt> attempts;

  /// The attempt the driver is making right now, if any (a delivery has at most one).
  DeliveryAttempt? get activeAttempt {
    for (final attempt in attempts) {
      if (attempt.isInProgress) return attempt;
    }
    return null;
  }

  factory Delivery.fromJson(Map<String, dynamic> json) {
    final staff = json['assignedTo'];
    final address = json['deliveryAddress'];
    return Delivery(
      id: asString(json['id']),
      deliveryNumber: asString(json['deliveryNumber']),
      orderId: asString(json['orderId']),
      orderNumber: asString(json['orderNumber']),
      status: asString(json['status']),
      assignedTo: staff is Map<String, dynamic> ? AssignedStaff.fromJson(staff) : null,
      address: address is Map<String, dynamic> ? DeliveryAddress.fromJson(address) : const DeliveryAddress(),
      scheduledAt: asDateTime(json['scheduledAt']),
      dispatchedAt: asDateTime(json['dispatchedAt']),
      completedAt: asDateTime(json['completedAt']),
      note: asStringOrNull(json['note']),
      cancelReason: asStringOrNull(json['cancelReason']),
      items: _list(json['items'], DeliveryLine.fromJson),
      attempts: _list(json['attempts'], DeliveryAttempt.fromJson),
      cashRefund: CashRefund.fromJson(json['cashRefund']),
      exchange: DeliveryExchange.fromJson(json['exchange']),
      payment: DeliveryPayment.fromJson(json['payment']),
    );
  }
}

/// A problem the driver reported on the road (torn bag, refused delivery, ...).
class DeliveryIncident {
  const DeliveryIncident({
    required this.id,
    required this.incidentType,
    required this.description,
    required this.status,
    this.allocationId,
    this.affectedBaseQuantity,
    this.evidenceImageUrl,
    this.resolutionType,
    this.resolutionNote,
    this.reportedAt,
  });

  final String id;
  final String incidentType;
  final String description;
  final String status;

  /// The lot (of a delivery line) the problem is about, when the driver named one.
  final String? allocationId;
  final int? affectedBaseQuantity;
  final String? evidenceImageUrl;
  final String? resolutionType;
  final String? resolutionNote;
  final DateTime? reportedAt;

  bool get isOpen => status == IncidentStatus.open;

  factory DeliveryIncident.fromJson(Map<String, dynamic> json) => DeliveryIncident(
        id: asString(json['id']),
        incidentType: asString(json['incidentType']),
        description: asString(json['description']),
        status: asString(json['status']),
        allocationId: asStringOrNull(json['allocationId']),
        affectedBaseQuantity: json['affectedBaseQuantity'] == null ? null : asInt(json['affectedBaseQuantity']),
        evidenceImageUrl: asStringOrNull(json['evidenceImageUrl']),
        resolutionType: asStringOrNull(json['resolutionType']),
        resolutionNote: asStringOrNull(json['resolutionNote']),
        reportedAt: asDateTime(json['reportedAt']),
      );
}
