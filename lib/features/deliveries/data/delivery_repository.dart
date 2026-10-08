import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/app_exception.dart';
import '../../../core/network/dio_provider.dart';
import '../../../core/network/paged.dart';
import 'delivery_detail_models.dart';
import 'delivery_models.dart';

/// `/api/deliveries`. The server shows a driver only the deliveries assigned to them, so nothing here names the driver.
class DeliveryRepository {
  DeliveryRepository(this._dio);

  final Dio _dio;

  /// One page of deliveries. The server takes a single [status] per call (or none for every status).
  /// [fromDate] and [toDate] are `yyyy-MM-dd` and filter on the appointment day.
  Future<Paged<DeliveryListItem>> list({
    String? status,
    String? search,
    String? fromDate,
    String? toDate,
    int page = 1,
    int pageSize = 20,
  }) =>
      guardApi(() async {
        final response = await _dio.get<Map<String, dynamic>>(
          '/api/deliveries',
          queryParameters: {
            if (status != null) 'status': status,
            if (search != null && search.trim().isNotEmpty) 'search': search.trim(),
            if (fromDate != null) 'fromDate': fromDate,
            if (toDate != null) 'toDate': toDate,
            'page': page,
            'pageSize': pageSize,
          },
        );
        return Paged.fromJson(response.data ?? const {}, DeliveryListItem.fromJson);
      });

  /// The full delivery: lines, lots with their expiry dates, attempts with their photos.
  Future<Delivery> detail(String id) => guardApi(() async {
        final response = await _dio.get<Map<String, dynamic>>('/api/deliveries/$id');
        return Delivery.fromJson(response.data ?? const {});
      });

  /// The incidents reported on a delivery, newest first as the server orders them.
  Future<List<DeliveryIncident>> incidents(String id) => guardApi(() async {
        final response = await _dio.get<List<dynamic>>('/api/deliveries/$id/incidents');
        return (response.data ?? const []).whereType<Map<String, dynamic>>().map(DeliveryIncident.fromJson).toList(growable: false);
      });

  /// Starts an attempt that carries everything still to be delivered (an empty body means "all"). The server allows one
  /// running attempt per delivery and only after the store has sent the trip out.
  Future<DeliveryAttempt> startAttempt(String id) => guardApi(() async {
        final response = await _dio.post<Map<String, dynamic>>('/api/deliveries/$id/attempts', data: const <String, dynamic>{});
        return DeliveryAttempt.fromJson(response.data ?? const {});
      });

  /// How many deliveries have [status]: a page of one row, read for its `totalCount`.
  Future<int> count({required String status}) async => (await list(status: status, pageSize: 1)).totalCount;
}

final deliveryRepositoryProvider = Provider<DeliveryRepository>((ref) => DeliveryRepository(ref.watch(dioProvider)));
