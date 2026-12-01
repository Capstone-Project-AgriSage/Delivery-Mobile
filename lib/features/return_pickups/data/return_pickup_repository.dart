import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/app_exception.dart';
import '../../../core/network/dio_provider.dart';
import '../../../core/network/paged.dart';
import 'return_pickup_models.dart';

/// `/api/return-pickups` (FLOW_4 §6a). The server shows a driver only the pickups assigned to them. The photo is uploaded
/// first with the delivery-proof upload, and the address it returns is what [pickedUp] sends.
class ReturnPickupRepository {
  ReturnPickupRepository(this._dio);

  final Dio _dio;

  Future<Paged<ReturnPickupListItem>> list({String? status, int page = 1, int pageSize = 50}) => guardApi(() async {
        final response = await _dio.get<Map<String, dynamic>>(
          '/api/return-pickups',
          queryParameters: {if (status != null) 'status': status, 'page': page, 'pageSize': pageSize},
        );
        return Paged.fromJson(response.data ?? const {}, ReturnPickupListItem.fromJson);
      });

  Future<ReturnPickupDetail> detail(String id) => guardApi(() async {
        final response = await _dio.get<Map<String, dynamic>>('/api/return-pickups/$id');
        return ReturnPickupDetail.fromJson(response.data ?? const {});
      });

  /// The goods are in the driver's hands; [proofImageUrl] is the address the photo upload returned.
  Future<ReturnPickupDetail> pickedUp(String id, String proofImageUrl) => guardApi(() async {
        final response = await _dio.post<Map<String, dynamic>>(
          '/api/return-pickups/$id/picked-up',
          data: {'proofImageUrl': proofImageUrl},
        );
        return ReturnPickupDetail.fromJson(response.data ?? const {});
      });

  /// The driver could not collect the goods; the store sees [reason] and arranges another visit.
  Future<ReturnPickupDetail> fail(String id, String reason) => guardApi(() async {
        final response = await _dio.post<Map<String, dynamic>>('/api/return-pickups/$id/fail', data: {'reason': reason});
        return ReturnPickupDetail.fromJson(response.data ?? const {});
      });
}

final returnPickupRepositoryProvider =
    Provider<ReturnPickupRepository>((ref) => ReturnPickupRepository(ref.watch(dioProvider)));
