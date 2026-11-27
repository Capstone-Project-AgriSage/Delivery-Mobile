import 'package:delivery_mobile/features/deliveries/data/delivery_detail_models.dart';
import 'package:delivery_mobile/features/deliveries/data/delivery_models.dart';

// Shapes follow DeliveryResponse in FLOW_2 §7.

/// A full delivery, as `GET /api/deliveries/{id}` answers it: one line of 3 bags of 50 kg (a bag is 50 base units),
/// 100 base units (2 bags) still to deliver, from lot L01; an older lot (OLD9) was swapped out.
Delivery detailOf({
  String id = 'd-1',
  String status = DeliveryStatus.outForDelivery,
  List<DeliveryAttempt> attempts = const [],
  DeliveryAddress address = const DeliveryAddress(
    recipientName: 'Nguyễn Văn An',
    recipientPhone: '0912 345 678',
    addressLine: 'Ấp 2',
    ward: 'Xã Thới Đông',
    district: 'Thới Lai',
    province: 'Cần Thơ',
  ),
  String? note,
  String? cancelReason,
  DateTime? scheduledAt,
}) =>
    Delivery(
      id: id,
      deliveryNumber: 'DL-20261008-0001',
      orderId: 'o-1',
      orderNumber: 'OD-20261008-0003',
      status: status,
      address: address,
      scheduledAt: scheduledAt,
      note: note,
      cancelReason: cancelReason,
      attempts: attempts,
      items: [
        DeliveryLine(
          id: 'l-1',
          orderItemId: 'oi-1',
          sku: 'NPK-16',
          productName: 'Phân NPK 16-16-8',
          packagingName: 'Bao 50kg',
          plannedQuantity: 3,
          plannedBaseQuantity: 150,
          deliveredBaseQuantity: 50,
          remainingBaseQuantity: 100,
          status: 'PARTIALLY_DELIVERED',
          allocations: [
            DeliveryAllocation(
              id: 'a-1',
              inventoryLotId: 'lot-1',
              lotNumber: 'L01',
              expiryDate: DateTime.utc(2027, 1, 31),
              allocatedBaseQuantity: 150,
              deliveredBaseQuantity: 50,
              releasedBaseQuantity: 0,
              status: 'PARTIALLY_DELIVERED',
            ),
            const DeliveryAllocation(
              id: 'a-0',
              inventoryLotId: 'lot-0',
              lotNumber: 'OLD9',
              allocatedBaseQuantity: 100,
              deliveredBaseQuantity: 0,
              releasedBaseQuantity: 100,
              status: 'RELEASED',
            ),
          ],
        ),
      ],
    );

DeliveryAttempt attemptOf({
  int number = 1,
  String status = AttemptStatus.success,
  String? receiver,
  String? proof,
  String? failure,
  String? note,
  String? by,
}) =>
    DeliveryAttempt(
      id: 'att-$number',
      attemptNumber: number,
      status: status,
      startedAt: DateTime.utc(2026, 10, 8, 2, 0),
      receiverName: receiver,
      proofImageUrl: proof,
      failureReasonCode: failure,
      note: note,
      items: const [],
      attemptedByUserId: by,
    );

DeliveryIncident incidentOf({String status = IncidentStatus.open, String type = 'DAMAGED', String? resolution, String? note}) =>
    DeliveryIncident(
      id: 'inc-1',
      incidentType: type,
      description: 'Rách 1 bao trên đường',
      status: status,
      reportedAt: DateTime.utc(2026, 10, 8, 4, 0),
      resolutionType: resolution,
      resolutionNote: note,
    );

Map<String, dynamic> deliveryDetailJson() => {
      'id': 'd-1',
      'deliveryNumber': 'DL-20261008-0001',
      'orderId': 'o-1',
      'orderNumber': 'OD-20261008-0003',
      'status': 'OUT_FOR_DELIVERY',
      'assignedTo': {'userId': 'u-9', 'fullName': 'Lê Văn Tài', 'phoneNumber': '0911111111'},
      'deliveryAddress': {
        'recipientName': 'Nguyễn Văn An',
        'recipientPhone': '0912345678',
        'addressLine': 'Ấp 2',
        'ward': null,
        'district': 'Thới Lai',
        'province': 'Cần Thơ',
        'latitude': 10.0452,
        'longitude': 105.7469,
      },
      'scheduledAt': null,
      'dispatchedAt': '2026-10-08T23:00:00+00:00',
      'completedAt': null,
      'note': 'Giao buổi sáng',
      'cancelReason': null,
      'items': [
        {
          'id': 'l-1',
          'orderItemId': 'oi-1',
          'sku': 'NPK-16',
          'productName': 'Phân NPK 16-16-8',
          'packagingName': 'Bao 50kg',
          'plannedQuantity': 3,
          'plannedBaseQuantity': 150,
          'deliveredBaseQuantity': 50,
          'cancelledBaseQuantity': 0,
          'remainingBaseQuantity': 100,
          'status': 'PARTIALLY_DELIVERED',
          'allocations': [
            {
              'id': 'a-1',
              'inventoryLotId': 'lot-1',
              'lotNumber': 'L01',
              'expiryDate': '2027-01-31',
              'allocatedBaseQuantity': 150,
              'deliveredBaseQuantity': 50,
              'releasedBaseQuantity': 0,
              'status': 'PARTIALLY_DELIVERED',
            },
          ],
        },
      ],
      'attempts': [
        {
          'id': 'att-1',
          'attemptNumber': 1,
          'status': 'PARTIAL_SUCCESS',
          'attemptedBy': {'userId': 'u-9', 'fullName': 'Lê Văn Tài'},
          'startedAt': '2026-10-08T02:00:00+00:00',
          'completedAt': '2026-10-08T03:00:00+00:00',
          'receiverName': 'Nguyễn Văn An',
          'proofImageUrl': 'https://files.example/delivery-proofs/2026/10/a.jpg',
          'failureReasonCode': 'CUSTOMER_ABSENT',
          'note': null,
          'items': [
            {'allocationId': 'a-1', 'lotNumber': 'L01', 'attemptedBaseQuantity': 150, 'deliveredBaseQuantity': 50, 'failedBaseQuantity': 100},
          ],
        },
        {
          'id': 'att-2',
          'attemptNumber': 2,
          'status': 'IN_PROGRESS',
          'startedAt': '2026-10-09T02:00:00+00:00',
          'items': [],
        },
      ],
    };
