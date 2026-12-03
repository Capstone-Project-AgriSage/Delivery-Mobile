import '../../../core/utils/json_utils.dart';

/// Statuses of a return pickup (FLOW_4 §6a): the store sends the driver to collect a customer's returned goods.
abstract class ReturnPickupStatus {
  static const assigned = 'ASSIGNED';
  static const pickedUp = 'PICKED_UP';
  static const failed = 'FAILED';
  static const cancelled = 'CANCELLED';

  static String label(String status) => switch (status) {
        assigned => 'Chờ đi lấy',
        pickedUp => 'Đã lấy hàng',
        failed => 'Không lấy được',
        cancelled => 'Đã hủy',
        _ => status,
      };
}

/// One pickup in the driver's list (`GET /api/return-pickups`).
class ReturnPickupListItem {
  const ReturnPickupListItem({
    required this.id,
    required this.salesReturnId,
    required this.returnNumber,
    required this.orderNumber,
    required this.status,
    required this.customerName,
    required this.contactName,
    required this.contactPhone,
    required this.addressLine,
    required this.ward,
    required this.district,
    required this.province,
    required this.scheduledAt,
    required this.itemCount,
    required this.assignedToName,
    this.isExchange = false,
  });

  factory ReturnPickupListItem.fromJson(Map<String, dynamic> json) => ReturnPickupListItem(
        isExchange: asString(json['kind']) == 'EXCHANGE',
        id: asString(json['id']),
        salesReturnId: asString(json['salesReturnId']),
        returnNumber: asString(json['returnNumber']),
        orderNumber: asString(json['orderNumber']),
        status: asString(json['status']),
        customerName: asString(json['customerName']),
        contactName: asString(json['contactName']),
        contactPhone: asString(json['contactPhone']),
        addressLine: asString(json['addressLine']),
        ward: asStringOrNull(json['ward']),
        district: asStringOrNull(json['district']),
        province: asString(json['province']),
        scheduledAt: asDateTime(json['scheduledAt']),
        itemCount: asInt(json['itemCount']),
        assignedToName: asString(json['assignedToName']),
      );

  final String id;
  final String salesReturnId;
  final String returnNumber;
  final String orderNumber;
  final String status;
  final String customerName;
  final String contactName;
  final String contactPhone;
  final String addressLine;
  final String? ward;
  final String? district;
  final String province;
  final DateTime? scheduledAt;
  final int itemCount;
  final String assignedToName;

  /// The goods are those of an exchange at home (the store then delivers the replacement), not a plain return.
  final bool isExchange;

  /// "Đổi hàng" or "Trả hàng", as the driver reads it on the list and the detail.
  String get kindLabel => isExchange ? 'Đổi hàng' : 'Trả hàng';

  String get fullAddress => [addressLine, ward, district, province].whereType<String>().where((part) => part.trim().isNotEmpty).join(', ');
}

/// A returned line to collect: no prices, only what and how much.
class ReturnPickupItem {
  const ReturnPickupItem({
    required this.productName,
    required this.sku,
    required this.packagingName,
    required this.returnedBaseQuantity,
    required this.conversionToBase,
  });

  factory ReturnPickupItem.fromJson(Map<String, dynamic> json) => ReturnPickupItem(
        productName: asString(json['productName']),
        sku: asString(json['sku']),
        packagingName: asString(json['packagingName']),
        returnedBaseQuantity: asInt(json['returnedBaseQuantity']),
        conversionToBase: asInt(json['conversionToBase'], 1),
      );

  final String productName;
  final String sku;
  final String packagingName;
  final int returnedBaseQuantity;
  final int conversionToBase;

  /// "2 Chai 500ml" when the quantity is whole packages, otherwise the base quantity.
  String get quantityText {
    final conversion = conversionToBase <= 0 ? 1 : conversionToBase;
    if (returnedBaseQuantity % conversion == 0) return '${returnedBaseQuantity ~/ conversion} $packagingName';
    return '$returnedBaseQuantity (đơn vị lẻ)';
  }
}

/// The whole pickup (`GET /api/return-pickups/{id}`).
class ReturnPickupDetail {
  const ReturnPickupDetail({
    required this.summary,
    required this.note,
    required this.pickedUpAt,
    required this.proofImageUrl,
    required this.failedAt,
    required this.failureReason,
    required this.returnStatus,
    required this.items,
  });

  factory ReturnPickupDetail.fromJson(Map<String, dynamic> json) => ReturnPickupDetail(
        summary: ReturnPickupListItem.fromJson(json),
        note: asStringOrNull(json['note']),
        pickedUpAt: asDateTime(json['pickedUpAt']),
        proofImageUrl: asStringOrNull(json['proofImageUrl']),
        failedAt: asDateTime(json['failedAt']),
        failureReason: asStringOrNull(json['failureReason']),
        returnStatus: asString(json['returnStatus']),
        items: asObjectList(json['items']).map(ReturnPickupItem.fromJson).toList(growable: false),
      );

  final ReturnPickupListItem summary;
  final String? note;
  final DateTime? pickedUpAt;
  final String? proofImageUrl;
  final DateTime? failedAt;
  final String? failureReason;
  final String returnStatus;
  final List<ReturnPickupItem> items;

  /// Only an ASSIGNED pickup can still be completed or reported as failed.
  bool get isOpen => summary.status == ReturnPickupStatus.assigned;
}
