import 'package:delivery_mobile/core/network/app_exception.dart';
import 'package:delivery_mobile/core/network/paged.dart';
import 'package:delivery_mobile/features/return_pickups/data/return_pickup_models.dart';
import 'package:delivery_mobile/features/return_pickups/data/return_pickup_repository.dart';

/// The server's JSON for one pickup (`GET /api/return-pickups/{id}`).
Map<String, dynamic> pickupJson({String id = 'p-1', String status = 'ASSIGNED', String? failureReason}) => {
      'id': id,
      'salesReturnId': 'r-1',
      'returnNumber': 'RT-20261201-0001',
      'orderNumber': 'OD-20261130-0001',
      'status': status,
      'customerName': 'Nguyễn Văn Hùng',
      'contactName': 'Nguyễn Văn Hùng',
      'contactPhone': '0918 234 567',
      'addressLine': 'Ấp Thới Thuận',
      'ward': 'Xã Thới Lai',
      'district': null,
      'province': 'Cần Thơ',
      'scheduledAt': '2026-12-02T02:00:00Z',
      'itemCount': 1,
      'assignedToName': 'Tài xế An',
      'createdAt': '2026-12-01T03:00:00Z',
      'note': 'Gọi trước khi đến',
      'pickedUpAt': status == 'PICKED_UP' ? '2026-12-02T02:30:00Z' : null,
      'proofImageUrl': status == 'PICKED_UP' ? 'https://files.example/delivery-proofs/1.jpg' : null,
      'failedAt': failureReason == null ? null : '2026-12-02T02:30:00Z',
      'failureReason': failureReason,
      'returnStatus': 'APPROVED',
      'items': [
        {'productName': 'Filia 525SE', 'sku': 'FILIA-100', 'packagingName': 'Chai 100ml', 'returnedBaseQuantity': 2, 'conversionToBase': 1},
      ],
    };

/// A server that keeps pickups in memory and records what the driver did.
class FakeReturnPickupRepository implements ReturnPickupRepository {
  FakeReturnPickupRepository([Map<String, Map<String, dynamic>>? pickups]) : pickups = pickups ?? {};

  final Map<String, Map<String, dynamic>> pickups;
  final pickedUpCalls = <(String, String)>[];
  final failCalls = <(String, String)>[];

  /// Set to make the next completion fail like the server would (e.g. the store cancelled meanwhile).
  AppException? completeError;

  @override
  Future<Paged<ReturnPickupListItem>> list({String? status, int page = 1, int pageSize = 50}) async {
    final items = pickups.values.where((p) => status == null || p['status'] == status).map(ReturnPickupListItem.fromJson).toList();
    return Paged(items: items, page: page, pageSize: pageSize, totalCount: items.length);
  }

  @override
  Future<ReturnPickupDetail> detail(String id) async {
    final json = pickups[id];
    if (json == null) throw const AppException(kind: AppErrorKind.notFound, message: 'Không tìm thấy.');
    return ReturnPickupDetail.fromJson(json);
  }

  @override
  Future<ReturnPickupDetail> pickedUp(String id, String proofImageUrl) async {
    if (completeError != null) throw completeError!;
    pickedUpCalls.add((id, proofImageUrl));
    pickups[id] = {...pickups[id]!, 'status': 'PICKED_UP', 'proofImageUrl': proofImageUrl};
    return ReturnPickupDetail.fromJson(pickups[id]!);
  }

  @override
  Future<ReturnPickupDetail> fail(String id, String reason) async {
    failCalls.add((id, reason));
    pickups[id] = {...pickups[id]!, 'status': 'FAILED', 'failureReason': reason};
    return ReturnPickupDetail.fromJson(pickups[id]!);
  }
}
