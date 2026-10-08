import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/app_exception.dart';
import '../../../core/network/dio_provider.dart';
import '../../../core/network/paged.dart';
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

  /// How many deliveries have [status]: a page of one row, read for its `totalCount`.
  Future<int> count({required String status}) async => (await list(status: status, pageSize: 1)).totalCount;
}

final deliveryRepositoryProvider = Provider<DeliveryRepository>((ref) => DeliveryRepository(ref.watch(dioProvider)));
