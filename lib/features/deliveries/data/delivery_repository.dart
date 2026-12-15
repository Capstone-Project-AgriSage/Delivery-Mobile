import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/app_exception.dart';
import '../../../core/network/dio_provider.dart';
import '../../../core/network/paged.dart';
import '../../../core/utils/json_utils.dart';
import 'delivery_attempt_logic.dart';
import 'delivery_detail_models.dart';
import 'delivery_models.dart';
import 'location_sample.dart';
import 'proof_photo.dart';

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

  Future<String> createCodPayment(String id) => guardApi(() async {
    final response = await _dio.post<Map<String, dynamic>>('/api/deliveries/$id/cod-payment');
    return asString(response.data?['checkoutUrl']);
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

  /// Ends the running attempt. The answer is the whole delivery in its new state.
  Future<Delivery> completeAttempt(String id, String attemptId, CompleteAttemptRequest request) => guardApi(() async {
        final response = await _dio.post<Map<String, dynamic>>(
          '/api/deliveries/$id/attempts/$attemptId/complete',
          data: request.toJson(),
        );
        return Delivery.fromJson(response.data ?? const {});
      });

  /// Sends positions of the running attempt (1-100 per call). The server answers 422 once the attempt has ended, and
  /// ignores points it already has, so a batch may be sent again after a network error.
  Future<void> sendLocations(String id, String attemptId, List<LocationSample> points) => guardApi(() async {
        await _dio.post<Map<String, dynamic>>(
          '/api/deliveries/$id/attempts/$attemptId/locations',
          data: {'points': [for (final point in points) point.toJson()]},
        );
      });

  /// The route of an attempt, oldest point first (FLOW_2 §9a). A driver reads the routes of their own deliveries.
  Future<List<LocationSample>> route(String id, String attemptId) => guardApi(() async {
        final response = await _dio.get<List<dynamic>>('/api/deliveries/$id/attempts/$attemptId/locations');
        return [for (final point in response.data ?? const []) LocationSample.fromJson(point as Map<String, dynamic>)];
      });

  Future<DeliveryIncident> reportIncident(String id, CreateIncidentRequest request) => guardApi(() async {
        final response = await _dio.post<Map<String, dynamic>>('/api/deliveries/$id/incidents', data: request.toJson());
        return DeliveryIncident.fromJson(response.data ?? const {});
      });

  /// Uploads a proof photo (multipart, field `file`) and returns the address the server gave it. That address, and no
  /// other, is what a completed attempt or an incident may carry.
  Future<String> uploadProofPhoto(PickedPhoto photo) => guardApi(() async {
        final form = FormData.fromMap({
          'file': await MultipartFile.fromFile(
            photo.path,
            filename: 'proof.${photo.type.extension}',
            contentType: DioMediaType.parse(photo.type.mimeType),
          ),
        });
        final response = await _dio.post<Map<String, dynamic>>('/api/files/delivery-proofs', data: form);
        final url = asString(response.data?['url']);
        if (url.isEmpty) {
          throw const AppException(kind: AppErrorKind.unknown, message: 'Không tải được ảnh lên. Vui lòng thử lại.');
        }
        return url;
      });

  /// The recipient's signature for a cash refund (exchange at home): a PNG drawn on the phone, uploaded like a proof photo.
  Future<String> uploadSignature(List<int> pngBytes) => guardApi(() async {
        final form = FormData.fromMap({
          'file': MultipartFile.fromBytes(pngBytes, filename: 'signature.png', contentType: DioMediaType.parse('image/png')),
        });
        final response = await _dio.post<Map<String, dynamic>>('/api/files/delivery-proofs', data: form);
        final url = asString(response.data?['url']);
        if (url.isEmpty) {
          throw const AppException(kind: AppErrorKind.unknown, message: 'Không tải được chữ ký lên. Vui lòng thử lại.');
        }
        return url;
      });

  /// How many deliveries have [status]: a page of one row, read for its `totalCount`.
  Future<int> count({required String status}) async => (await list(status: status, pageSize: 1)).totalCount;
}

final deliveryRepositoryProvider = Provider<DeliveryRepository>((ref) => DeliveryRepository(ref.watch(dioProvider)));
